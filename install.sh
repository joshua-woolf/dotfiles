#!/usr/bin/env bash
#
# Idempotent bootstrap for this macOS home-machine dotfiles repo.
# Safe to re-run: every step checks its own state and no-ops if already done.
#
# Usage: ./install.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CURRENT_STEP=""

log() {
  CURRENT_STEP="$1"
  printf '\033[1;34m==>\033[0m %s\n' "$1"
}
skip() { printf '\033[2;37m  - %s\033[0m\n' "$1"; }

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This bootstrap targets macOS only." >&2
  exit 1
fi

install_rosetta() {
  log "Rosetta"
  if [[ "$(uname -m)" != "arm64" || -f /Library/Apple/usr/libexec/oah/libRosettaRuntime ]] ||
    /usr/sbin/pkgutil --pkg-info com.apple.pkg.RosettaUpdateAuto >/dev/null 2>&1; then
    skip "already installed (or not needed)"
    return
  fi
  sudo softwareupdate --install-rosetta --agree-to-license
}

find_homebrew() {
  local candidate
  type -P brew && return
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$candidate" && -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return
    fi
  done
  return 1
}

install_homebrew() {
  local brew_bin installer shellenv

  log "Homebrew"
  if brew_bin=$(find_homebrew); then
    skip "already installed"
  else
    installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)
    /bin/bash -c "$installer"
    brew_bin=$(find_homebrew) || {
      echo "Homebrew was installed but its executable could not be found." >&2
      return 1
    }
  fi
  shellenv=$("$brew_bin" shellenv bash)
  eval "$shellenv"
}

install_brew_bundle() {
  log "Homebrew bundle"
  brew bundle --file "${SCRIPT_DIR}/Brewfile"
}

apply_dotfiles() {
  "${SCRIPT_DIR}/stow.sh"
}

install_mise_tools() {
  log "mise tools"
  if ! command -v mise >/dev/null 2>&1; then
    skip "mise not found — skipping"
    return
  fi
  mise install
}

configure_macos() {
  log "macOS defaults"
  defaults write com.apple.finder AppleShowAllFiles -bool true
  killall Finder 2>/dev/null || true
}

print_extras() {
  cat <<'EOF'

==> Done. The following one-off / interactive steps are NOT automated —
    run them by hand as needed:

  # Authenticate with GitHub
  gh auth login

  # .NET Aspire workload + CLI + C# language server
  dotnet workload install aspire
  dotnet tool install --global aspire.cli
  dotnet tool install --global csharp-ls
EOF
}

main() {
  install_rosetta
  install_homebrew
  install_brew_bundle
  apply_dotfiles
  install_mise_tools
  configure_macos
  print_extras
}

# Under `set -e` a failed step exits silently, leaving a half-configured machine
# with no indication of which step died. `log` records the current one.
report_failure() {
  local status=$?
  [[ $status -eq 0 ]] && return 0
  printf '\033[1;31m==>\033[0m %s\n' \
    "Failed during: ${CURRENT_STEP:-startup} (exit ${status})" >&2
}
trap report_failure EXIT

main "$@"
