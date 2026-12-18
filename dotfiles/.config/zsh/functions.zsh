# Shell functions.

# Resolve the Stow link while sourcing, before the caller changes directory.
typeset -g _dotfiles_root="${${(%):-%x}:A:h:h:h:h}"
function doctor {
  "$_dotfiles_root/scripts/doctor" "$@"
}

# Force-remove every docker container, then prune unused images, networks and volumes.
function drm {
  setopt local_options pipe_fail
  if ! command -v docker >/dev/null 2>&1; then
    echo "docker not found — nothing to remove." >&2
    return 1
  fi
  if ! _confirm "Force-remove all Docker containers and prune unused data?"; then
    echo "Cancelled."
    return 0
  fi

  local failed=0
  docker ps -aq | xargs -r docker rm -f || failed=1
  docker system prune --volumes --force || failed=1
  docker volume ls -qf dangling=true | xargs -r docker volume rm || failed=1
  return "$failed"
}

# Ask before an operation that can remove user data.
function _confirm {
  local response
  read -r "response?$1 [y/N] " || { print; return 1; }
  print
  [[ "$response" == [Yy] ]]
}

# Run a command when installed, while allowing optional tools to be absent.
function _run_if_available {
  local command_name="$1"
  shift
  if command -v "$command_name" >/dev/null 2>&1; then
    "$command_name" "$@"
  else
    echo "Skipping $command_name (not installed)."
  fi
}

# Scaffold a new repo from the template into $REPOS_DIR and open it.
function nr {
  local repo_name="${1:-}"
  local root_directory="${REPOS_DIR:-$HOME/Repos}"
  local destination staging_directory

  if [[ $# -ne 1 || -z "$repo_name" ]]; then
    echo "Usage: nr <name>" >&2
    return 2
  fi
  if [[ "$repo_name" == -* || "$repo_name" == */* || "$repo_name" == "." || "$repo_name" == ".." ]]; then
    echo "Error: repository name must be a single directory name." >&2
    return 2
  fi

  mkdir -p -- "$root_directory" || return 1
  destination="${root_directory}/${repo_name}"
  if [[ -e "$destination" || -L "$destination" ]]; then
    echo "Error: destination already exists: $destination" >&2
    return 1
  fi

  staging_directory=$(mktemp -d "${root_directory}/.nr.XXXXXX") || return 1
  if ! git clone https://github.com/joshua-woolf/starter-template.git "$staging_directory"; then
    echo "Error: template clone failed; no repository was created." >&2
    rm -rf -- "$staging_directory"
    return 1
  fi
  if ! rm -rf -- "$staging_directory/.git"; then
    echo "Error: could not remove template Git history; leaving staging directory:" >&2
    echo "       $staging_directory" >&2
    return 1
  fi
  if ! git -C "$staging_directory" init; then
    echo "Error: could not initialise the new repository; leaving staging directory:" >&2
    echo "       $staging_directory" >&2
    return 1
  fi
  if ! git -C "$staging_directory" add --all \
    || ! git -C "$staging_directory" commit -m "Initial commit from template"; then
    echo "Error: could not create the initial commit; leaving staging directory:" >&2
    echo "       $staging_directory" >&2
    return 1
  fi
  if ! mv -- "$staging_directory" "$destination"; then
    echo "Error: could not publish the new repository; leaving staging directory:" >&2
    echo "       $staging_directory" >&2
    return 1
  fi
  code "$destination"
}

# Update the OS, apps, SDKs and all local git repos.
function update {
  local failed=0

  sudo softwareupdate -i -a || failed=1
  mise upgrade || failed=1
  brew update || failed=1
  brew upgrade --greedy --yes || failed=1
  ugr || failed=1

  if (( failed )); then
    echo "Update completed with failures." >&2
    return 1
  fi
  echo "Update completed successfully."
}

# Fetch up to four independent repositories at a time. Linked worktrees
# share refs, so fetch once per common Git directory and fast-forward in order.
function ugr {
  setopt local_options null_glob no_monitor no_bg_nice
  local root_directory="${REPOS_DIR:-$HOME/Repos}"
  if [[ ! -d "$root_directory" ]]; then
    echo "Error: Directory '$root_directory' does not exist." >&2
    return 1
  fi

  local -A seen
  local -a repos pids updated skipped failed
  local dir common worktrees entry tree upstream
  local -i first i concurrency=4
  for dir in "$root_directory"/*(-/); do
    [[ -e "$dir/.git" || ( -f "$dir/HEAD" && -d "$dir/objects" ) ]] || continue
    if ! common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir); then
      failed+=("$dir (invalid repository)")
      continue
    fi
    [[ -z ${seen[$common]:-} ]] || continue
    seen[$common]=1
    repos+=("$dir")
  done

  for (( first=1; first <= $#repos; first+=concurrency )); do
    pids=()
    for dir in "${(@)repos[first,first+concurrency-1]}"; do
      GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch --quiet --all --prune --jobs=1 &
      pids+=($!)
    done
    for (( i=1; i <= $#pids; i++ )); do
      dir=$repos[first+i-1]
      if ! wait "$pids[i]"; then
        failed+=("$dir (fetch)")
        continue
      fi
      if ! git -C "$dir" worktree prune ||
        ! worktrees=$(git -C "$dir" worktree list --porcelain -z); then
        failed+=("$dir (worktree metadata)")
        continue
      fi
      for entry in "${(@0)worktrees}"; do
        [[ "$entry" == 'worktree '* ]] || continue
        tree=${entry#worktree }
        if [[ "$tree" == "$common" ]]; then
          skipped+=("$tree (bare repository)")
        elif [[ ! -d "$tree" ]]; then
          skipped+=("$tree (unavailable)")
        elif ! upstream=$(git -C "$tree" rev-parse -q --verify '@{u}' 2>/dev/null); then
          skipped+=("$tree (no upstream)")
        elif git -C "$tree" merge-base --is-ancestor "$upstream" HEAD; then
          skipped+=("$tree (up to date or ahead)")
        elif git -C "$tree" merge --quiet --ff-only "$upstream"; then
          updated+=("$tree")
        else
          failed+=("$tree (fast-forward)")
        fi
      done
    done
  done

  echo "Updated ($#updated)"
  for tree in "${updated[@]}"; do print -r -- "  $tree"; done
  echo "Skipped ($#skipped)"
  for tree in "${skipped[@]}"; do print -r -- "  $tree"; done
  echo "Failed ($#failed)"
  for tree in "${failed[@]}"; do print -r -- "  $tree" >&2; done
  (( $#failed == 0 ))
}

# Pick a context and optionally change its saved namespace. Wait for both
# selections before writing kubeconfig so Escape cancels the switch.
function kc {
  if ! command -v kubectl >/dev/null 2>&1 || ! command -v fzf >/dev/null 2>&1; then
    echo "kc needs both kubectl and fzf on PATH." >&2
    return 1
  fi

  local current current_ns contexts context configured namespaces namespace keep
  current=$(kubectl config current-context 2>/dev/null)
  if [[ -n "$current" ]]; then
    current_ns=$(kubectl config view --minify -o 'jsonpath={.contexts[0].context.namespace}')
  fi
  contexts=$(kubectl config get-contexts -o name) || return 1
  context=$(fzf --height=40% --header="Current context: ${current:-none}  Namespace: ${current_ns:-default}" \
    --prompt='context> ' <<< "$contexts") || return 1
  [[ -n "$context" ]] || return 1

  configured=$(kubectl --context="$context" config view --minify \
    -o 'jsonpath={.contexts[0].context.namespace}') || return 1
  keep="Keep configured namespace (${configured:-default})"
  if namespaces=$(kubectl --context="$context" --request-timeout=5s get namespaces \
    -o 'jsonpath={range .items[*]}{.metadata.name}{"\n"}{end}'); then
    namespace=$(printf '%s\n' "$keep" "${(@f)namespaces}" |
      fzf --height=40% --header="Context: $context" --prompt='namespace> ') || return 1
    if [[ -n "$namespace" && "$namespace" != "$keep" ]]; then
      kubectl config set-context "$context" --namespace="$namespace" || return 1
      configured="$namespace"
    fi
  else
    echo "Could not list namespaces. Keeping the configured namespace." >&2
  fi
  kubectl config use-context "$context" || return 1
  echo "Namespace: ${configured:-default}"
}

# Empty the trash on every mounted volume and clear the quarantine history.
function emptytrash {
  if ! _confirm "Permanently delete the trash on all volumes and clear quarantine history?"; then
    echo "Cancelled."
    return 0
  fi

  # null_glob so an unmatched /Volumes or asl glob drops out instead of aborting
  # the whole command, which is what the old single-line alias did.
  setopt local_options null_glob
  local failed=0
  local -a quarantine_databases

  sudo rm -rfv "$HOME/.Trash" /Volumes/*/.Trashes /private/var/log/asl/*.asl || failed=1

  quarantine_databases=("$HOME"/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV*)
  if (( ${#quarantine_databases} )); then
    sqlite3 "${quarantine_databases[1]}" 'delete from LSQuarantineEvent' || failed=1
  fi

  if (( failed )); then
    echo "Emptying the trash completed with failures." >&2
    return 1
  fi
}

# Docker's data lives on /mnt/data. Trim free blocks so the sparse VM disk
# releases host storage while keeping its configured capacity.
function _trim_rancher_disk {
  if ! command -v rdctl >/dev/null 2>&1 || ! rdctl shell true >/dev/null 2>&1; then
    echo "Skipping Rancher Desktop trim (VM unavailable)."
    return 0
  fi

  local disk="$HOME/Library/Application Support/rancher-desktop/lima/0/disk"
  local before after
  echo "Trimming Rancher Desktop VM disk..."
  before=$(du -h "$disk" 2>/dev/null | cut -f1)
  rdctl shell sudo -n fstrim /mnt/data || return 1
  after=$(du -h "$disk" 2>/dev/null | cut -f1)
  if [[ -n "$before" && -n "$after" ]]; then
    echo "Rancher Desktop disk usage on host: $before -> $after"
  fi
}

# Reclaim space from caches, unused toolchains and Docker data.
function clean {
  local failed=0
  _run_if_available brew cleanup --prune=all || failed=1
  _run_if_available brew autoremove || failed=1

  _run_if_available npm cache clean --force || failed=1
  rm -rf -- "$HOME/.npm/_npx"                 || failed=1 # npm cache clean only clears _cacache
  _run_if_available pnpm store prune || failed=1
  rm -rf -- "$HOME/.bun/install/cache"        || failed=1 # bun pm cache rm needs a package.json in cwd
  _run_if_available pip3 cache purge || failed=1
  _run_if_available gem cleanup || failed=1
  _run_if_available go clean -cache -testcache -modcache -fuzzcache || failed=1
  _run_if_available dotnet nuget locals all --clear || failed=1
  _run_if_available uv cache clean --force || failed=1
  rm -rf -- "$HOME/.cargo/registry/cache" "$HOME/.cargo/git/checkouts" || failed=1

  # Tool versions no longer referenced by any mise config. --tools so that
  # tracked configuration links are left alone.
  _run_if_available mise prune --tools --yes || failed=1

  _run_if_available trivy clean --vuln-db --java-db --scan-cache --checks-bundle || failed=1
  rm -rf -- "$HOME/Library/Caches/ms-playwright" || failed=1

  # Editor caches — reindexed on next launch.
  rm -rf -- "$HOME/Library/Caches/JetBrains" || failed=1
  rm -rf -- "$HOME/Library/Application Support/Code/Cache" \
         "$HOME/Library/Application Support/Code/CachedData" \
         "$HOME/Library/Application Support/Code/CachedExtensionVSIXs" || failed=1

  _run_if_available docker system prune --all --volumes --force || failed=1
  _trim_rancher_disk || failed=1

  # Each rust toolchain is ~1.3G and rustup never removes the old ones a mise
  # upgrade leaves behind. Keep the active toolchain and repoint rustup's default
  # at it first, so shells without mise activation still have a usable default,
  # then drop the rest. Skipped entirely if the active toolchain can't be read,
  # rather than risk uninstalling everything.
  if command -v rustup >/dev/null 2>&1; then
    local active_toolchain stale_toolchain
    active_toolchain="$(rustup show active-toolchain 2>/dev/null | cut -d' ' -f1)"
    if [ -n "$active_toolchain" ]; then
      rustup default "$active_toolchain" || failed=1
      for stale_toolchain in ${(f)"$(rustup toolchain list | cut -d' ' -f1)"}; do
        if [ -n "$stale_toolchain" ] && [ "$stale_toolchain" != "$active_toolchain" ]; then
          rustup toolchain uninstall "$stale_toolchain" || failed=1
        fi
      done

      # mise records each rust version as a symlink to ~/.cargo/bin, so mise
      # prune skips them and they outlive the toolchains removed above.
      # mise uninstall removes only the symlink, not ~/.cargo/bin.
      if command -v mise >/dev/null 2>&1; then
        local mise_rust_version
        for mise_rust_version in ${(f)"$(mise ls rust --installed --json | jq -r '.[].version')"}; do
          if [[ $active_toolchain != $mise_rust_version-* ]]; then
            mise uninstall "rust@$mise_rust_version" || failed=1
          fi
        done
      fi
    fi
  fi

  if (( failed )); then
    echo "Cleanup completed with failures." >&2
    return 1
  fi
  echo "Cleanup completed successfully."
}
