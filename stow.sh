#!/usr/bin/env bash
#
# Re-apply the dotfiles symlinks with GNU Stow. Idempotent: --restow removes
# stale links and recreates the current set. Conflicts (pre-existing
# non-symlink files) are surfaced rather than clobbered.
#
# Usage: ./stow.sh [--preflight]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Stow sees ignored files too. Never deploy private or generated files silently.
ignored=$(git ls-files --others --ignored --exclude-standard -- dotfiles ':!**/.DS_Store')
if [[ -n "$ignored" ]]; then
  printf 'Move ignored files out of the Stow package first:\n%s\n' "$ignored" >&2
  exit 1
fi

# Codex discovers linked skill directories but skips linked SKILL.md files.
# Refuse to merge a managed skill into a directory owned by another installer.
skills=dotfiles/.agents/skills
if [[ -d "$skills" ]]; then
  for target in "$HOME/.agents" "$HOME/.agents/skills"; do
    if [[ -L "$target" || (-e "$target" && ! -d "$target") ]]; then
      printf 'Stow conflict: %s\n' "$target" >&2
      exit 1
    fi
  done
  for source in "$skills"/*; do
    [[ -d "$source" ]] || continue
    target="$HOME/${source#dotfiles/}"
    [[ -L "$target" && "$target" -ef "$source" ]] && continue
    if [[ -e "$target" || -L "$target" ]]; then
      printf 'Stow conflict: %s\n' "$target" >&2
      exit 1
    fi
  done
fi

if [[ ${1:-} == --preflight ]]; then
  # Also works before Homebrew has installed Stow.
  conflicts=0
  while IFS= read -r -d '' source; do
    target="$HOME/${source#dotfiles/}"
    if [[ -d "$source" && ! -L "$source" ]]; then
      [[ -d "$target" && ! -L "$target" ]] && continue
    elif [[ -L "$target" && "$target" -ef "$source" ]]; then
      continue
    fi
    if [[ -e "$target" || -L "$target" ]]; then
      printf 'Stow conflict: %s\n' "$target" >&2
      conflicts=1
    fi
  done < <(find dotfiles -mindepth 1 -path "$skills" -prune -o ! -name .DS_Store -print0)
  exit "$conflicts"
elif [[ $# -ne 0 ]]; then
  echo "Usage: ./stow.sh [--preflight]" >&2
  exit 2
fi

if ! command -v stow >/dev/null 2>&1; then
  echo "stow not found — install it with 'brew install stow'." >&2
  exit 1
fi

stow_args=(--restow --ignore='\.DS_Store')

printf '\033[1;34m==>\033[0m %s\n' "Applying dotfiles with GNU Stow"
stow "${stow_args[@]}" --no-folding --ignore='^\.agents/skills$' -d dotfiles -t "$HOME" .
if [[ -d "$skills" ]]; then
  mkdir -p "$HOME/.agents/skills"
  stow "${stow_args[@]}" -d "$skills" -t "$HOME/.agents/skills" .
fi
