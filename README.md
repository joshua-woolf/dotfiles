# Configuration

My personal configuration for macOS at home. Managed with **GNU Stow** (symlinks),
**Homebrew** (apps and system utilities) and **mise** (SDKs, runtimes and versioned
developer CLIs).

## Setup

Clone the repo and run the bootstrap script. It is idempotent — safe to re-run at
any time.

```shell
REPOS_DIR="$HOME/Repos"
mkdir -p "$REPOS_DIR"
git clone https://github.com/joshua-woolf/dotfiles.git "$REPOS_DIR/dotfiles"
cd "$REPOS_DIR/dotfiles"
./install.sh --preflight
./install.sh
```

`install.sh` checks for the Rosetta runtime or package receipt on Apple Silicon.
It looks for Homebrew on `PATH`, then under `/opt/homebrew` and `/usr/local`.
After installing any missing prerequisites, it runs `brew bundle`, applies the
dotfiles with Stow, runs `mise install` and shows hidden files in Finder.
It prints one-off setup steps at the end. Preflight runs automatically before
installation. Use `--preflight` alone to check prerequisites, conflicting targets
and free space without installing anything. The default headroom is 10 GiB on
the home volume. Set `DOTFILES_MIN_FREE_GIB` to change that local policy.

Put optional machine-specific environment variables and shell overrides in
`~/.zshrc.local`. Zsh loads it last. Keep it outside the Stow package.
Stow refuses to deploy Git-ignored files other than `.DS_Store`, which it skips.

## Maintenance

Keep applications, shell utilities and system dependencies in the Brewfile.
Manage runtimes and versioned developer tools (including Argo CD, Buf, Go tools,
ShellCheck, shfmt and Trivy) in [mise](dotfiles/.config/mise/config.toml).
Python 3.14 is available alongside the latest default Python.

Update the Brewfile after installing/removing apps:

```shell
brew bundle dump --file=Brewfile --force --formula --cask --tap --mas --vscode --no-describe
```

Run `update --dry-run` to list available macOS, Homebrew and global mise updates.
Homebrew uses its current local metadata during previews. Run `update` to install
updates and fast-forward local repositories. Each step reports its result and time.
Use `update --project [--dry-run]` from a project to upgrade just its mise tools.

Re-apply the Stow symlinks after adding, moving or removing anything under
[`dotfiles/`](dotfiles):

```shell
./stow.sh
```

### Check your setup

Run `doctor` from any directory after loading the Zsh configuration, or run
`./scripts/doctor` from the checkout. The full audit checks configured commands,
the Homebrew bundle and every managed symlink in your home directory. It also
reports dangling links left behind by deleted dotfiles. Use `doctor --verbose`
to see paths, installed versions and symlink destinations. The VS Code settings
are checked against `mise which` for all six explicit binaries.

`doctor --fix` offers to unlink each dangling link that still points to its
exact deleted source in this checkout. Only an explicit `y` removes a link.
Missing paths, regular files and misdirected links require manual review.

For the same repository checks as CI, run

```shell
doctor --repo-only
```

Both modes check shell syntax, parse TOML, YAML and JSON, and verify a Stow
installation in a temporary home. These checks need Python 3.11+, Ruby, Git,
Zsh, jq and GNU Stow. To run just the cleanup tests, use
`zsh -f scripts/test-cleanup.zsh` from the checkout. The tests use a temporary
home and mock commands for `drm`, `emptytrash`, `clean` and `update`.
Run `python3 scripts/test-behaviour.py` for the offline Git, Kubernetes and
audit tests. CI also checks whitespace in the incoming commit range.

### Reclaim disk space

`clean` clears rebuildable caches and trims free Rancher Desktop VM blocks.
It leaves containers, volumes and installed toolchains alone. The report shows
the change in free space on the home volume per category and overall. Other
processes can affect these measurements.

Use `clean --dry-run` or `clean --deep --dry-run` to preview the commands and
estimate the size of the listed cache directories. Tool-managed caches and VM
blocks are excluded from the estimate. The deep preview shows Docker's disk
report separately.

**`clean --deep` asks for confirmation.** It also prunes unused packages,
non-Rust mise versions, large development caches, stopped containers, unused
Docker images, networks, build cache and unused anonymous volumes. Neither
mode uninstalls Rust toolchains or changes the rustup default.

Both `clean --deep` and `drm` use Rancher Desktop's local `~/.rd/docker.sock`
regardless of the selected Docker context. **`drm` removes all containers
and unused named volumes as well** after confirmation.

## Codex

Start in the repository you want to work on. In a new Zsh session, use `cc`
for development with automatic approval review, or `cca` for a read-only
audit with manual review of escalation requests. Run `codex --profile audit`
to use the same audit settings outside Zsh. Plain `codex` uses local defaults.

Stow links [personal instructions](dotfiles/.codex/AGENTS.md), the
[audit profile](dotfiles/.codex/audit.config.toml), themes and
[personal skills](dotfiles/.agents/skills). Each skill is linked as a whole
folder so Codex discovers its `SKILL.md`. If a destination already exists,
compare it with the source and back it up before running `./stow.sh`.
Keep credentials, session data, generated configuration, terminal hooks and
per-machine command approvals outside this repository.

| Skill | Use |
| --- | --- |
| `$repo-review` | Review a repository and prioritise findings |
| `$upgrade` | Check versions, compatibility and upgrade paths |
| `$ship` | Verify a change and perform the requested Git operations |
| `$macos-audit` | Check the Mac and report actionable findings |
| `$modernise` | Plan or carry out a migration while preserving behaviour |

## Rex

Stow links [init.lua](dotfiles/.config/rex/init.lua). Back up any existing
regular file at `~/.config/rex/init.lua` before linking. The original shortcuts
work on their own. A trusted checkout of Rex Power Tools at
`~/Repos/rex-powertools/powertools.lua` adds the following actions.

| Shortcut | Action |
| --- | --- |
| Control-Command-P | Switch project or worktree |
| Control-Command-K | Quick Actions for the current project |
| Control-Command-A | Find agents and programs reporting activity |

Quick Actions also opens Git worktree management, branch reviews, workspace
layouts, GitHub issues and checks, and the local agent usage report. Keep the
full Rex Power Tools checkout together. The Lua entry point loads adjacent
modules and uses Python 3 for the report.

The Brewfile includes Micro, Yazi, Scooter, Lazygit and Delta. Launch them
from Quick Actions or the Rex command palette (Shift-Command-P).
Run `rex config check` and `rex config reload` after changing the configuration.

## Terminal tools

These tools use the GitHub Dark Default palette. Yazi and Scooter share
[Codex's syntax theme](dotfiles/.codex/themes/github-dark-default.tmTheme)
for code previews. Scooter loads it through a relative symlink.

| Command | Integration |
| --- | --- |
| `git diff`, `git show`, `git log` | Delta displays paged output. Use `n` and `N` to move between sections. Interactive staging uses Delta for color only. |
| `lg` | Launch Lazygit with Delta diffs. Press `e` on a file to edit it in VS Code. |
| `micro <file>` | Edit in the terminal with two-space indentation and literal tabs in Makefiles. |
| `scooter [directory]` | Search and replace. Press `e` on a result to open the matching line in VS Code. |
| `y [directory]` | Browse in Yazi. Press `q` to change the shell directory or `Q` to stay put. Plain `yazi` leaves the shell directory alone. |

Yazi opens text files with `$EDITOR` or Micro if unset. Press `Shift-O`
to choose VS Code instead.

## VS Code

VS Code user settings are managed under
[`dotfiles/Library/Application Support/Code/User/`](<dotfiles/Library/Application Support/Code/User>).
Git uses VS Code for `git difftool` and `git mergetool`. The settings point to mise's `latest`
installations of Buf, Delve, gopls, OpenTofu, PowerShell and shfmt. If your
home directory differs, use `mise which <command>` to find each absolute path.
Running `./stow.sh` links them into the macOS VS Code profile. Extension IDs are
tracked as native `vscode` entries in [`Brewfile`](Brewfile), so `install.sh`
restores them through Homebrew Bundle alongside the other applications.

Refresh the Brewfile after installing or removing an extension:

```shell
brew bundle dump --file=Brewfile --force --formula --cask --tap --mas --vscode --no-describe
```

Extension versions are intentionally not pinned, so restoration installs the
current Marketplace versions. `brew bundle cleanup --file=Brewfile` can remove
installed extensions that are no longer declared, so review its list before
confirming cleanup.

## Aliases & functions

Defined in [`dotfiles/.config/zsh/`](dotfiles/.config/zsh) and
[`dotfiles/.gitconfig`](dotfiles/.gitconfig).

### Shell functions

| Command | Description |
| --- | --- |
| `doctor [--repo-only \| --fix] [--verbose]` | Check the repository and installation, run only repository checks, or offer stale link repairs. |
| `nr <name>` | Scaffold a new repo from the template into `$REPOS_DIR` and open it. |
| `update [--dry-run] [--project]` | Update the machine or just the current project's mise tools. |
| `ugr` | Fetch up to four repositories concurrently. Report incoming commits and skip dirty or divergent worktrees. Divergence and failures return a nonzero status. |
| `drm` | Force-remove every docker container, then prune images, networks and volumes. |
| `emptytrash` | Empty the trash on every mounted volume and clear the quarantine history. |
| `kc` | Mark the active context with `*` and select a context and namespace. Escape or interrupt cancels. An unavailable namespace list preserves the configured namespace. |
| `clean [--dry-run] [--deep]` | Preview or reclaim disk space, optionally including aggressive cleanup. |

`kc` prompts before accessing contexts whose names contain a separate
`prod` or `production` component, ignoring case. Set `KC_CONFIRM_PRODUCTION=0`
in `~/.zshrc.local` to disable that prompt.

Common aliases include `g` (git), `k` (kubectl), `d`/`dc`/`dcu`/`dcd` (Docker Compose),
`v`/`home` (open in VS Code), and `repos` (cd to `$REPOS_DIR`).

### Git aliases

| Alias | Description |
| --- | --- |
| `git gtm` | Fast-forward `main` and prune gone-upstream branches whose tips are ancestors of `main`. For unique commits, offer interactive deletion only if a clean trial merge leaves the tree identical. Noninteractive runs keep these branches. |
| `git l` | Compact one-line graph log. |
| `git ld [n]` | Your commits from the last `n` days (default 1). |
| `git u` | Fetch (prune) + prune worktrees + fast-forward pull. |
| `git s` | Short status with branch info. |
