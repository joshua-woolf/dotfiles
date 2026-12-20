"""Audit configuration and Stow links. Only --fix can change a home link."""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "dotfiles"
HOME = Path.home()
MISE_CONFIG = PACKAGE / ".config/mise/config.toml"
EDITOR = PACKAGE / "Library/Application Support/Code/User/settings.json"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def git_paths(*args):
    # Preserve whitespace, including newlines, in filenames.
    data = subprocess.check_output(["git", *args], cwd=ROOT)
    return {Path(os.fsdecode(name)) for name in data.split(b"\0") if name}


def parse_files(sources, suffix, configs):
    errors = []
    for source in sources:
        if source.suffix != suffix:
            continue
        try:
            parse = tomllib.loads if suffix == ".toml" else json.loads
            configs[source] = parse(source.read_text())
        except (OSError, ValueError) as exc:
            errors.append(f"{source}: {exc}")
    return errors


def check_executables(config, verbose):
    # Brew formulae and mise tools whose command differs from the package name.
    formulas = re.findall(r'^brew "([^"]+)"', (ROOT / "Brewfile").read_text(), re.M)
    names = {
        "awscli": "aws", "git-delta": "delta", "openssh": "ssh", "ripgrep": "rg",
        "opentofu": "tofu", "powershell": "pwsh", "rust": "rustc",
    }
    commands = {"brew", "code", "codex", "docker", "rdctl", "rustup", "zsh"}
    for tool in formulas + list(config.get("tools", {})):
        name = tool.split("/")[-1]
        if name not in {"zsh-autosuggestions", "zsh-syntax-highlighting"}:
            commands.add(names.get(name, name))
    versions = config.get("tools", {}).get("python", [])
    for version in versions if isinstance(versions, list) else [versions]:
        if isinstance(version, str) and re.fullmatch(r"\d+\.\d+", version):
            commands.add("python" + version)

    items = output("git", "config", "--file", "dotfiles/.gitconfig", "-z", "--list").split("\0")
    git_config = dict(item.split("\n", 1) for item in items if "\n" in item)
    for operation in ("diff", "merge"):
        tool = git_config.get(f"{operation}.tool")
        if tool:
            binary = "code" if tool == "vscode" else tool
            commands.add(git_config.get(f"{operation}tool.{tool}.path", binary))

    errors = []
    for command in sorted(commands):
        found = shutil.which(os.path.expanduser(command))
        if not found:
            errors.append(f"Missing or non-executable command: {command}")
        elif verbose:
            print(f"  {command} -> {Path(found).resolve()}")
    if verbose:
        # Query the package managers instead of executing arbitrary config entries.
        print("Homebrew versions\n" + output("brew", "list", "--versions", "--formula", *formulas))
        print("mise versions\n" + output("mise", "ls", "--current", "--offline", "--no-header"))
    return errors


def check_editor(settings, verbose):
    paths = {
        "buf": settings.get("buf.commandLine.path"),
        "tofu": settings.get("opentofu.languageServer.tofu.path"),
        "shfmt": settings.get("shellformat.path"),
    }
    go = settings.get("go.alternateTools", {})
    paths.update({name: go.get(name) for name in ("dlv", "gopls")})
    shells = settings.get("powershell.powerShellAdditionalExePaths", {})
    paths["pwsh"] = shells.get(settings.get("powershell.powerShellDefaultVersion"))
    errors = []
    for name, configured in paths.items():
        if not isinstance(configured, str) or not os.access(configured, os.X_OK):
            errors.append(f"Missing VS Code executable for {name}: {configured}")
            continue
        try:
            actual = Path(configured).resolve(strict=True)
            expected = Path(output("mise", "which", name)).resolve(strict=True)
            if not actual.is_file() or actual != expected:
                errors.append(f"{name}: VS Code uses {actual}, mise uses {expected}")
            elif verbose:
                print(f"  {name}: {configured} -> {expected}")
        except (OSError, subprocess.CalledProcessError) as exc:
            errors.append(f"Cannot verify {name}: {exc}")
    return errors


def link_source(source):
    # Each personal skill is linked as one directory, including any resources.
    skills = PACKAGE / ".agents/skills"
    if source.is_relative_to(skills):
        return skills / source.relative_to(skills).parts[0]
    return source


def check_links(target, sources, verbose):
    errors = []
    for source in sources:
        link = target / source.relative_to(PACKAGE)
        if not link.is_symlink():
            reason = "not a symlink" if link.exists() else "missing"
            errors.append(f"{link} ({reason}, expected a link to {source})")
        elif not link.exists() or link.resolve() != source.resolve():
            errors.append(f"{link} points to {link.readlink()}, expected {source}")
        elif verbose:
            print(f"  {link} -> {source}")
    return errors


def check_stow(sources, verbose):
    with tempfile.TemporaryDirectory(prefix="dotfiles-stow-") as tmp:
        target = Path(tmp)
        subprocess.run(
            [ROOT / "stow.sh"], cwd=ROOT, env={**os.environ, "HOME": tmp},
            check=True, stdout=subprocess.DEVNULL,
        )
        errors = check_links(target, sources, verbose)
        expected = {source.relative_to(PACKAGE) for source in sources}
        for link in target.rglob("*"):
            if link.is_symlink() and link.relative_to(target) not in expected:
                errors.append(f"Unexpected Stow link: {link.relative_to(target)}")
        return errors


def check_stale_links(fix):
    deleted = ("--name-only", "-z", "--no-renames", "--diff-filter=D", "--", "dotfiles")
    paths = git_paths("log", "--format=", *deleted) | git_paths("diff", "HEAD", *deleted)
    errors = []
    for name in sorted({link_source(ROOT / path).relative_to(ROOT) for path in paths}):
        link = HOME / name.relative_to("dotfiles")
        if not link.is_symlink() or link.exists():
            continue
        target = Path(os.path.abspath(link.parent / link.readlink()))
        if not target.is_relative_to(PACKAGE):
            continue
        message = f"Stale link: {link} -> {target}"
        if fix and target == ROOT / name and link.parent.resolve() == link.parent:
            original = link.lstat()
            try:
                answer = input(f"{message}\nUnlink this dangling symlink? [y/N] ")
            except EOFError:
                answer = ""
            if answer.lower() == "y":
                if link.is_symlink() and link.lstat() == original and not link.exists():
                    link.unlink()
                    print(f"Removed {link}")
                    continue
                message = f"Link changed during confirmation, left untouched: {link}"
        errors.append(message)
    return errors


def main():
    parser = argparse.ArgumentParser()
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--repo-only", action="store_true")
    modes.add_argument("--fix", action="store_true")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    failures = 0

    def check(label, fn, *params):
        nonlocal failures
        try:
            errors = fn(*params)
        except (OSError, ValueError, subprocess.CalledProcessError) as exc:
            errors = [str(exc)]
        if errors:
            failures += 1
            print(f"FAIL  {label}", file=sys.stderr)
            for error in errors:
                print(f"  {error}", file=sys.stderr)
        else:
            print(f"PASS  {label}")

    files = git_paths("ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "dotfiles")
    sources = sorted(ROOT / name for name in files if (ROOT / name).is_file())
    configs = {}
    check("TOML syntax", parse_files, sources, ".toml", configs)
    check("JSON syntax", parse_files, sources, ".json", configs)
    links = sorted({link_source(source) for source in sources})
    check(f"Stow manifest ({len(links)} paths)", check_stow, links, args.verbose)
    if not args.repo_only:
        check("Managed home links", check_links, HOME, links, args.verbose)
        check("Stale home links", check_stale_links, args.fix)
        if MISE_CONFIG in configs:
            check("Configured executables", check_executables, configs[MISE_CONFIG], args.verbose)
        else:
            print("SKIP  Executable checks require a valid mise config")
        if EDITOR in configs:
            check("VS Code paths match mise", check_editor, configs[EDITOR], args.verbose)
        else:
            print("SKIP  Editor checks require valid VS Code settings")
    return int(bool(failures))


if __name__ == "__main__":
    sys.exit(main())
