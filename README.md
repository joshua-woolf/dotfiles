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
./install.sh
```

`install.sh` checks for the Rosetta runtime or package receipt on Apple Silicon.
It looks for Homebrew on `PATH`, then under `/opt/homebrew` and `/usr/local`.
After installing any missing prerequisites, it runs `brew bundle`, applies the
dotfiles with Stow, runs `mise install` and shows hidden files in Finder.
It prints one-off setup steps at the end.

## Maintenance

Keep applications, shell utilities and system dependencies in the Brewfile.
Manage runtimes and versioned developer tools (including Argo CD, Buf, Go tools,
ShellCheck, shfmt and Trivy) in [mise](dotfiles/.config/mise/config.toml).
Python 3.14 is available alongside the latest default Python.

Update the Brewfile after installing/removing apps:

```shell
brew bundle dump --file=Brewfile --force --formula --cask --tap --mas --vscode --no-describe
```

Run `update` (see below) to keep the OS, apps, SDKs and local repos current.

Re-apply the Stow symlinks after adding, moving or removing anything under
[`dotfiles/`](dotfiles):

```shell
./stow.sh
```

### Check your setup

Run `doctor` from any directory after loading the Zsh configuration, or run
`./scripts/doctor` from the checkout. The full audit checks configured commands,
the Homebrew bundle and every managed symlink in your home directory. It also
reports dangling links left behind by deleted dotfiles. It never repairs links.

For the same repository checks as CI, run

```shell
doctor --repo-only
```

Both modes check shell syntax, parse TOML, YAML and JSON, and verify a Stow
installation in a temporary home. These checks need Python 3.11+, Ruby, Git,
Zsh and GNU Stow. To run just the cleanup tests, use
`zsh -f scripts/test-cleanup.zsh` from the checkout. The tests use a temporary
home and mock commands for `drm`, `emptytrash` and `clean`.

## VS Code

VS Code user settings are managed under
[`dotfiles/Library/Application Support/Code/User/`](<dotfiles/Library/Application Support/Code/User>).
Git uses VS Code for diffs and merges. The settings point to mise's `latest`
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
| `doctor [--repo-only]` | Audit the repository and local installation, or run only the repository checks. |
| `nr <name>` | Scaffold a new repo from the template into `$REPOS_DIR` and open it. |
| `update` | Update macOS, `mise`, Homebrew, and all local repos. |
| `ugr` | Fetch up to four repositories at a time under `$REPOS_DIR`, fast-forward their worktrees and list updated, skipped and failed checkouts. |
| `drm` | Force-remove every docker container, then prune images, networks and volumes. |
| `emptytrash` | Empty the trash on every mounted volume and clear the quarantine history. |
| `kc` | Show the current Kubernetes context and namespace, then select a context and keep or change its saved namespace. Escape cancels. If listing namespaces fails, switch with the saved namespace. |
| `clean` | Clear package-manager, editor and scanner caches, remove unused tool versions and Rust toolchains, prune Docker data and trim the running Rancher Desktop VM to reclaim host space. |

Common aliases include `g` (git), `k` (kubectl), `d`/`dc`/`dcu`/`dcd` (Docker Compose),
`v`/`home` (open in VS Code), and `repos` (cd to `$REPOS_DIR`).

### Git aliases

| Alias | Description |
| --- | --- |
| `git gtm` | Go to `main`, prune, fast-forward, and delete branches whose upstream is gone once their changes are in `main`, including squash and rebase merges. Branches with changes not in `main` are kept and listed. |
| `git l` | Compact one-line graph log. |
| `git ld [n]` | Your commits from the last `n` days (default 1). |
| `git u` | Fetch (prune) + prune worktrees + fast-forward pull. |
| `git s` | Short status with branch info. |
