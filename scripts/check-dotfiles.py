"""Check the repository, plus the user's installation unless run with --repo-only."""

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


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True)


def check_executables(config, settings):
    # The Brewfile uses one literal formula per line. Plugins supply no commands.
    formulas = re.findall(r'^brew "([^"]+)"', (ROOT / "Brewfile").read_text(), re.M)
    names = {
        "awscli": "aws",
        "openssh": "ssh",
        "ripgrep": "rg",
        "opentofu": "tofu",
        "powershell": "pwsh",
        "rust": "rustc",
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

    items = git("config", "--file", "dotfiles/.gitconfig", "-z", "--list").split("\0")
    git_config = dict(item.split("\n", 1) for item in items if "\n" in item)
    for operation in ("diff", "merge"):
        tool = git_config.get(f"{operation}.tool")
        if tool:
            binary = "code" if tool == "vscode" else tool
            commands.add(git_config.get(f"{operation}tool.{tool}.path", binary))

    for key in ("go.alternateTools", "powershell.powerShellAdditionalExePaths"):
        commands.update(settings.get(key, {}).values())
    for key in ("buf.commandLine.path", "opentofu.languageServer.tofu.path", "shellformat.path"):
        if settings.get(key):
            commands.add(settings[key])

    errors = []
    for command in sorted(commands):
        if not shutil.which(os.path.expanduser(command)):
            errors.append(f"Missing or non-executable command: {command}")
    if not errors:
        print(f"Verified {len(commands)} configured executables.")
    return errors


def check_links(target, sources):
    errors = []
    for source in sources:
        link = target / source.relative_to(PACKAGE)
        if not link.is_symlink():
            reason = "not a symlink" if link.exists() else "missing"
            errors.append(f"{link} ({reason}, expected a link to {source})")
        elif not link.exists() or link.resolve() != source.resolve():
            errors.append(f"{link} points to {link.readlink()}, expected {source}")
    if not errors:
        location = "home directory" if target == HOME else "temporary installation"
        print(f"Verified {len(sources)} Stow links in the {location}.")
    return errors


def check_stale_links():
    # Stow cannot discover old links once their source paths have disappeared.
    deleted = ("--name-only", "-z", "--no-renames", "--diff-filter=D", "--", "dotfiles")
    paths = git("log", "--format=", *deleted) + git("diff", "HEAD", *deleted)
    errors = []
    for name in sorted(set(paths.split("\0")) - {""}):
        link = HOME / Path(name).relative_to("dotfiles")
        if link.is_symlink() and not link.exists():
            target = Path(os.path.abspath(link.parent / link.readlink()))
            if target.is_relative_to(PACKAGE):
                errors.append(f"Stale link: {link} -> {target}")
    return errors


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo-only", action="store_true")
    args = parser.parse_args()
    files = git("ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "dotfiles")
    sources = [ROOT / name for name in files.split("\0") if name and (ROOT / name).is_file()]
    configs = {}
    errors = []
    for source in sources:
        if source.suffix in {".toml", ".json"}:
            try:
                parse = tomllib.loads if source.suffix == ".toml" else json.loads
                configs[source] = parse(source.read_text())
            except (OSError, ValueError) as exc:
                errors.append(f"{source}: {exc}")
    if not errors:
        print(f"Parsed {len(configs)} TOML and JSON files.")

    # Exercise the actual Stow options in an empty, disposable home, even in CI.
    with tempfile.TemporaryDirectory(prefix="dotfiles-stow-") as tmp:
        subprocess.run(
            [ROOT / "stow.sh"],
            cwd=ROOT,
            env={**os.environ, "HOME": tmp},
            check=True,
            stdout=subprocess.DEVNULL,
        )
        errors.extend(check_links(Path(tmp), sources))

    if not args.repo_only:
        errors.extend(check_links(HOME, sources))
        errors.extend(check_stale_links())
        mise = configs.get(PACKAGE / ".config/mise/config.toml", {})
        settings = configs.get(PACKAGE / "Library/Application Support/Code/User/settings.json", {})
        errors.extend(check_executables(mise, settings))
    for error in errors:
        print(error, file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
