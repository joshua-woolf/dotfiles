"""Offline integration tests. All Git remotes and command state are disposable."""

import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
FUNCTIONS = ROOT / "dotfiles/.config/zsh/functions.zsh"
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("audit", ROOT / "scripts/check-dotfiles.py")
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


class Behaviour(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name).resolve()
        self.repos = self.home / "test repos"
        self.repos.mkdir()
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.config = self.home / ".gitconfig"
        shutil.copyfile(ROOT / "dotfiles/.gitconfig", self.config)
        self.env = dict(HOME=str(self.home), PATH=f"{self.bin}:{os.environ['PATH']}",
                        REPOS_DIR=str(self.repos), FUNCTIONS=str(FUNCTIONS),
                        GIT_CONFIG_NOSYSTEM="1", GIT_ALLOW_PROTOCOL="file",
                        GIT_TERMINAL_PROMPT="0", LC_ALL="C")

    def cmd(self, *args, cwd=None, stdin="", rc=0):
        result = subprocess.run(args, env=self.env, cwd=cwd or self.home, text=True,
                                input=stdin, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, rc, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def git(self, cwd, *args):
        return self.cmd("git", *args, cwd=cwd).strip()

    def shell(self, command, **kwargs):
        return self.cmd("zsh", "-fc", 'source "$FUNCTIONS" || exit 99; ' + command, **kwargs)

    def stub(self, name, script):
        exe = self.bin / name
        exe.write_text("#!/bin/sh\n" + script + "\n")
        exe.chmod(0o755)

    def seed(self):
        repo = self.home / "source"
        repo.mkdir()
        self.git(repo, "init", "-b", "main")
        (repo / "file").write_text("base\n")
        self.git(repo, "add", ".")
        self.git(repo, "commit", "-m", "base")
        return repo

    def test_yazi_changes_directory_only_on_successful_selection(self):
        self.stub("yazi", '''
            test "$1" = "$REPOS_DIR" || exit 2
            file=${2#--cwd-file=}
            test -f "$file" || exit 3
            echo "$file" > "$HOME/cwd-path"
            if [ "$MODE" != cancel ]; then
                printf %s "$1" > "$file"
            fi
            if [ "$MODE" = fail ]; then exit 7; fi
        ''')
        for mode, expected, rc in (("select", self.repos, 0), ("cancel", self.home, 0),
                                   ("fail", self.home, 7)):
            with self.subTest(mode=mode):
                self.env["MODE"] = mode
                out = self.shell('y "$REPOS_DIR"; result=$?; pwd; exit $result', rc=rc)
                self.assertEqual(out.strip(), str(expected))
                self.assertFalse(Path((self.home / "cwd-path").read_text().strip()).exists())

    def test_nr_local_template_and_existing_destination(self):
        source = self.seed()
        self.git(source, "config", "--global", f"url.{source.as_uri()}.insteadOf",
                 "https://github.com/joshua-woolf/starter-template.git")
        self.stub("code", 'echo "$1" > "$HOME/opened"')
        self.shell("nr 'new repo'")
        dest = self.repos / "new repo"
        self.assertEqual((self.home / "opened").read_text().strip(), str(dest))
        self.assertEqual(self.git(dest, "log", "--format=%s"), "Initial commit from template")
        self.assertEqual(self.git(dest, "remote"), "")
        self.shell("nr 'new repo'", rc=1)
        self.shell("nr ../escape", rc=2)
        self.assertEqual((dest / "file").read_text(), "base\n")
        self.assertFalse(list(self.repos.glob(".nr.*")))

    def test_ugr_worktrees_and_failures(self):
        source = self.seed()
        for name in ("clean", "dirty", "diverged", "broken", "current"):
            self.git(self.repos, "clone", str(source), name)
        for name in ("a.git", "b.git"):
            self.git(self.repos, "init", "--bare", name)
        self.git(self.repos / "clean", "worktree", "add", "--detach", str(self.repos / "extra"))
        self.git(self.repos / "diverged", "commit", "--allow-empty", "-m", "private work")
        self.git(self.repos / "broken", "remote", "set-url", "origin", str(self.home / "missing"))
        (self.repos / "dirty/untracked").touch()
        base = self.git(source, "rev-parse", "HEAD")
        for label in ("one", "two"):
            self.git(source, "commit", "--allow-empty", "-m", label)
        out = self.shell("ugr", rc=1)
        for text in ("Updated (2)", "Dirty (1)", "Diverged (1)", "Failed (1)",
                     "1 ahead, 2 incoming", "dirty (2 incoming)", "extra (no upstream)"):
            self.assertIn(text, out)
        self.assertEqual(out.count("(bare repository)"), 2)
        self.assertEqual(out.count("extra (no upstream)"), 1)
        self.assertEqual(self.git(self.repos / "dirty", "rev-parse", "HEAD"), base)
        self.assertEqual(self.git(self.repos / "clean", "rev-parse", "HEAD"),
                         self.git(source, "rev-parse", "HEAD"))
        self.git(self.repos / "broken", "remote", "set-url", "origin", str(source))
        self.git(self.repos / "diverged", "switch", "--detach")
        self.assertIn("Updated (1)", self.shell("ugr"))

    def test_gtm_only_deletes_integrated_history(self):
        repo = self.seed()
        remote = self.home / "remote.git"
        self.git(repo, "init", "--bare", str(remote))
        self.git(repo, "remote", "add", "origin", str(remote))
        self.git(repo, "branch", "merged")
        for name in ("indent", "reverted", "squashed"):
            self.git(repo, "switch", "-c", name, "merged")
            (repo / name).write_text("if flag:\n    run()\n    report()\n")
            self.git(repo, "add", name)
            self.git(repo, "commit", "-m", name)
            self.git(repo, "switch", "main")
            if name == "reverted":
                self.git(repo, "cherry-pick", name)
                self.git(repo, "revert", "--no-edit", "HEAD")
            else:
                if name == "indent":
                    text = "if flag:\n    run()\nreport()\n"
                else:
                    text = "if flag:\n    run()\n    report()\n"
                (repo / name).write_text(text)
                self.git(repo, "add", name)
                self.git(repo, "commit", "-m", "main " + name)
        for name in ("merged", "indent", "reverted", "squashed"):
            self.git(repo, "config", f"branch.{name}.remote", "origin")
            self.git(repo, "config", f"branch.{name}.merge", "refs/heads/" + name)
        self.git(repo, "push", "-u", "origin", "main")
        out = self.git(repo, "gtm")
        self.assertIn("Review squashed", out)
        remaining = self.git(repo, "for-each-ref", "--format=%(refname:strip=2)", "refs/heads")
        self.assertEqual(set(remaining.splitlines()), {"main", "indent", "reverted", "squashed"})

    def test_kc_selection_interrupt_and_production(self):
        self.stub("kubectl", r'''
echo "$*" >> "$HOME/calls"
case "$*" in
  "config current-context") echo dev ;;
  "config get-contexts -o name") printf 'dev\nteam-prod\n' ;;
  *"get namespaces"*) printf 'default\nlogs\n'; exit "${LOOKUP:-0}" ;;
  *"config view"*) echo default ;;
esac
''')
        self.stub("fzf", r'''
case "$*" in
  *"namespace>"*) cat >/dev/null; [ "$PICK" != cancel ] || exit 130; echo "$PICK" ;;
  *) cat > "$HOME/options"; grep -F "$TARGET" "$HOME/options" ;;
esac
''')
        log = self.home / "calls"
        self.env.update(TARGET="team-prod", PICK="logs")
        self.shell("kc", stdin="n\n", rc=1)
        self.assertIn("* dev", (self.home / "options").read_text())
        self.assertNotIn("get namespaces", log.read_text())
        self.env.update(LOOKUP="130")
        self.shell("kc", stdin="y\n", rc=130)
        self.env.update(LOOKUP="0", PICK="cancel")
        self.shell("kc", stdin="y\n", rc=130)
        self.assertNotIn("use-context", log.read_text())
        self.assertNotIn("set-context", log.read_text())
        self.env.update(PICK="logs")
        self.shell("kc", stdin="y\n")
        self.assertIn("config set-context team-prod --namespace=logs", log.read_text())
        self.assertIn("config use-context team-prod", log.read_text())
        log.write_text("")
        self.env.update(KC_CONFIRM_PRODUCTION="0", LOOKUP="1")
        self.shell("kc")
        self.assertNotIn("set-context", log.read_text())
        self.assertIn("config use-context team-prod", log.read_text())

    def test_fix_requires_consent_and_matching_target(self):
        old = self.home / ".old"
        old.symlink_to(audit.PACKAGE / ".old")
        other = self.home / ".other"
        other.symlink_to(audit.PACKAGE / ".wrong")
        with patch.object(audit, "HOME", self.home), patch.object(
            audit, "git_paths", return_value={Path("dotfiles/.old"), Path("dotfiles/.other")}
        ):
            with patch("builtins.input", return_value="n"):
                self.assertEqual(len(audit.check_stale_links(True)), 2)
                self.assertTrue(old.is_symlink())
            with patch("builtins.input", return_value="y"), patch("builtins.print"):
                self.assertEqual(len(audit.check_stale_links(True)), 1)
                self.assertFalse(old.is_symlink())
                self.assertTrue(other.is_symlink())

    def test_editor_follows_mise_even_when_old_binary_still_exists(self):
        tool = self.bin / "current"
        self.stub("current", "exit 0")
        self.stub("old", "exit 0")
        latest = self.bin / "latest"
        latest.symlink_to(tool)
        settings = {
            "buf.commandLine.path": str(latest),
            "shellformat.path": str(latest),
            "opentofu.languageServer.tofu.path": str(latest),
            "powershell.powerShellDefaultVersion": "mise",
            "powershell.powerShellAdditionalExePaths": {"mise": str(latest)},
            "go.alternateTools": {"dlv": str(latest), "gopls": str(latest)},
        }
        with patch.object(audit, "output", return_value=str(tool)):
            self.assertEqual(audit.check_editor(settings, False), [])
            settings["go.alternateTools"]["dlv"] = str(self.bin / "old")
            errors = audit.check_editor(settings, False)
            self.assertEqual(len(errors), 1)
            self.assertIn("dlv", errors[0])

    def test_stow_links_skill_directories_and_preserves_other_skills(self):
        repo = self.seed()
        shutil.copy(ROOT / "stow.sh", repo)
        source = repo / "dotfiles/.agents/skills/example"
        source.mkdir(parents=True)
        (source / "SKILL.md").write_text("example")
        skills = self.home / ".agents/skills"
        other = skills / "unmanaged"
        other.mkdir(parents=True)
        (other / "SKILL.md").write_text("keep")
        target = skills / "example"
        for _ in range(2):
            self.cmd("./stow.sh", "--preflight", cwd=repo)
            self.cmd("./stow.sh", cwd=repo)
            self.assertTrue(target.is_symlink())
            self.assertEqual(target.resolve(), source)
            self.assertFalse((target / "SKILL.md").is_symlink())
            self.assertEqual((other / "SKILL.md").read_text(), "keep")
        target.unlink()
        target.mkdir()
        for args in [("--preflight",), ()]:
            self.assertIn("conflict", self.cmd("./stow.sh", *args, cwd=repo, rc=1))
            self.assertEqual(list(target.iterdir()), [])

    def test_preflight_and_ignored_file(self):
        repo = self.seed()
        shutil.copy(ROOT / "stow.sh", repo)
        (repo / "dotfiles").mkdir()
        (repo / "dotfiles/.sample").touch()
        self.cmd("./stow.sh", "--preflight", cwd=repo)
        (self.home / ".sample").touch()
        self.assertIn("conflict", self.cmd("./stow.sh", "--preflight", cwd=repo, rc=1))
        (repo / ".gitignore").write_text(".env\n")
        (repo / "dotfiles/.env").touch()
        self.assertIn("ignored files", self.cmd("./stow.sh", cwd=repo, rc=1))
        self.assertFalse((self.home / ".env").is_symlink())


if __name__ == "__main__":
    unittest.main()
