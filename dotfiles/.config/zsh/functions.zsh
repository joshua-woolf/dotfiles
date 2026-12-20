# Shell functions.

# Resolve the Stow link while sourcing, before the caller changes directory.
typeset -g _dotfiles_root="${${(%):-%x}:A:h:h:h:h}"
function doctor {
  "$_dotfiles_root/scripts/doctor" "$@"
}

# Yazi writes the final directory on q and leaves the file empty on Q.
function y {
  local tmp destination
  tmp=$(mktemp -t yazi-cwd.XXXXXX) || return 1
  {
    command yazi "$@" --cwd-file="$tmp" || return $?
    destination=$(<"$tmp")
    if [[ -n "$destination" && "$destination" != "$PWD" ]]; then
      builtin cd -- "$destination"
    fi
  } always {
    rm -f -- "$tmp"
  }
}

# Address Rancher Desktop's local socket directly, even in a remote context.
_rd_docker() (
  unset DOCKER_HOST DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH
  docker --host "unix://$HOME/.rd/docker.sock" "$@"
)

function drm {
  if ! command -v docker >/dev/null 2>&1; then
    echo "Docker is not installed." >&2
    return 1
  fi
  if ! _confirm "Remove ALL Rancher Desktop containers and unused volumes, including named volumes?"; then
    echo "Cancelled."
    return 0
  fi

  # Never pipe a partial listing into a destructive operation.
  local containers volumes
  containers=$(_rd_docker ps -aq) || return 1
  if [[ -n "$containers" ]]; then
    _rd_docker rm -f "${(@f)containers}" || return 1
  fi
  _rd_docker system prune --volumes --force || return 1
  volumes=$(_rd_docker volume ls -qf dangling=true) || return 1
  if [[ -n "$volumes" ]]; then
    _rd_docker volume rm "${(@f)volumes}" || return 1
  fi
}

# Ask before an operation that can remove user data.
function _confirm {
  local response
  read -r "response?$1 [y/N] " || { print; return 1; }
  print
  [[ "$response" == [Yy] ]]
}

# Used by clean. Dry runs print the exact arguments without executing them.
function _clean_run {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Skipping $1 (not installed)."
  elif (( dry )); then
    print -r -- "  ${(j: :)@}"
  else
    "$@"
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

function _update_step {
  local label=$1 result=OK
  local -i start=$SECONDS rc=0
  shift
  echo "==> $label"
  "$@" || { rc=$?; result="FAILED ($rc)"; }
  printf '%s  %s  %ds\n' "$result" "$label" "$(( SECONDS - start ))"
  return "$rc"
}

# Keep global maintenance independent of the calling project's mise config.
function update {
  local -i dry=0 project=0 failed=0 start=$SECONDS
  local -a flags
  local option
  for option in "$@"; do
    case "$option" in
      --dry-run) dry=1; flags=(--dry-run) ;;
      --project) project=1 ;;
      *) echo "Usage: update [--dry-run] [--project]" >&2; return 2 ;;
    esac
  done

  if (( project )); then
    _update_step "Project mise tools" mise upgrade --no-global "${flags[@]}" || failed=1
  else
    if (( dry )); then
      _update_step "macOS preview" softwareupdate --list || failed=1
      _update_step "Homebrew preview" env HOMEBREW_NO_AUTO_UPDATE=1 brew outdated --greedy || failed=1
    else
      _update_step "macOS" sudo softwareupdate -i -a || failed=1
      if _update_step "Homebrew metadata" brew update; then
        _update_step "Homebrew packages" brew upgrade --greedy --yes || failed=1
      else
        echo "Skipping upgrades because brew update failed." >&2
        failed=1
      fi
    fi
    _update_step "Global mise tools" mise upgrade --global "${flags[@]}" || failed=1
    if (( ! dry )); then
      _update_step "Git repositories" ugr || failed=1
    fi
  fi
  echo "Total time: $(( SECONDS - start ))s"
  return "$failed"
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
  local -a repos commons pids updated skipped dirty diverged failed
  local dir common worktrees entry tree upstream changes counts ahead behind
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
    commons+=("$common")
  done

  for (( first=1; first <= $#repos; first+=concurrency )); do
    pids=()
    for dir in "${(@)repos[first,first+concurrency-1]}"; do
      GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch --quiet --all --prune --jobs=1 &
      pids+=($!)
    done
    for (( i=1; i <= $#pids; i++ )); do
      dir=$repos[first+i-1]
      common=$commons[first+i-1]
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
        elif ! changes=$(git -C "$tree" status --porcelain); then
          failed+=("$tree (status)")
        elif ! upstream=$(git -C "$tree" rev-parse -q --verify '@{u}' 2>/dev/null); then
          if [[ -n "$changes" ]]; then
            dirty+=("$tree (no upstream)")
          else
            skipped+=("$tree (no upstream)")
          fi
        elif ! counts=$(git -C "$tree" rev-list --left-right --count "HEAD...$upstream"); then
          failed+=("$tree (commit counts)")
        else
          read -r ahead behind <<< "$counts"
          if (( ahead && behind )); then
            diverged+=("$tree ($ahead ahead, $behind incoming)")
          fi
          if [[ -n "$changes" ]]; then
            dirty+=("$tree ($behind incoming)")
          elif (( ! behind )); then
            skipped+=("$tree ($ahead ahead, 0 incoming)")
          elif (( ! ahead )); then
            if git -C "$tree" merge --quiet --ff-only "$upstream"; then
              updated+=("$tree ($behind incoming)")
            else
              failed+=("$tree (fast-forward)")
            fi
          fi
        fi
      done
    done
  done

  echo "Updated ($#updated)"
  for tree in "${updated[@]}"; do print -r -- "  $tree"; done
  echo "Skipped ($#skipped)"
  for tree in "${skipped[@]}"; do print -r -- "  $tree"; done
  echo "Dirty ($#dirty)"
  for tree in "${dirty[@]}"; do print -r -- "  $tree"; done
  echo "Diverged ($#diverged)"
  for tree in "${diverged[@]}"; do print -r -- "  $tree"; done
  echo "Failed ($#failed)"
  for tree in "${failed[@]}"; do print -r -- "  $tree" >&2; done
  (( $#failed == 0 && $#diverged == 0 ))
}

# Pick a context and optionally change its saved namespace. Wait for both
# selections before writing kubeconfig so Escape cancels the switch.
function kc {
  if ! command -v kubectl >/dev/null 2>&1 || ! command -v fzf >/dev/null 2>&1; then
    echo "kc needs both kubectl and fzf on PATH." >&2
    return 1
  fi

  local current current_ns contexts context configured namespaces namespace keep rc
  local production='(^|[^[:alnum:]])(prod|production)([^[:alnum:]]|$)'
  current=$(kubectl config current-context 2>/dev/null)
  if [[ -n "$current" ]]; then
    current_ns=$(kubectl config view --minify -o 'jsonpath={.contexts[0].context.namespace}')
  fi
  contexts=$(kubectl config get-contexts -o name) || return 1
  context=$(for context in "${(@f)contexts}"; do
    if [[ "$context" == "$current" ]]; then
      print -r -- "* $context"
    else
      print -r -- "  $context"
    fi
  done | fzf --height=40% --header="Current context: ${current:-none}  Namespace: ${current_ns:-default}" \
    --prompt='context> ') || return $?
  context=${context#\* }
  context=${context#  }
  [[ -n "$context" ]] || return 1
  if [[ ${KC_CONFIRM_PRODUCTION:-1} != 0 && ${(L)context} =~ $production ]]; then
    _confirm "Use production context $context?" || return 1
  fi

  configured=$(kubectl --context="$context" config view --minify \
    -o 'jsonpath={.contexts[0].context.namespace}') || return 1
  keep="Keep configured namespace (${configured:-default})"
  if namespaces=$(kubectl --context="$context" --request-timeout=5s get namespaces \
    -o 'jsonpath={range .items[*]}{.metadata.name}{"\n"}{end}'); then
    namespace=$(printf '%s\n' "$keep" "${(@f)namespaces}" |
      fzf --height=40% --header="Context: $context" --prompt='namespace> ') || return $?
    [[ -n "$namespace" ]] || return 1
    if [[ "$namespace" != "$keep" ]]; then
      kubectl config set-context "$context" --namespace="$namespace" || return 1
      configured="$namespace"
    fi
  else
    rc=$?
    (( rc < 128 )) || return "$rc"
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
  local -a quarantine_databases

  sudo rm -rfv "$HOME/.Trash" /Volumes/*/.Trashes /private/var/log/asl/*.asl || return 1

  quarantine_databases=("$HOME"/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV*)
  if (( ${#quarantine_databases} )); then
    sqlite3 "${quarantine_databases[1]}" 'delete from LSQuarantineEvent' || return 1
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

# The cleanup helpers share the local dry/deep flags and estimate in clean.
function _clean_paths {
  if (( dry )); then
    local item size
    for item in "$@"; do
      print -r -- "  $item"
      [[ -e "$item" && ! -L "$item" ]] || continue
      size=$(du -sk "$item") || return 1
      (( estimate += ${size%%[[:space:]]*} )) || true
    done
  else
    rm -rf -- "$@"
  fi
}

function _clean_packages {
  if (( ! deep )); then
    _clean_run brew cleanup || return 1
  fi
  _clean_run npm cache clean --force || return 1
  _clean_run pip3 cache purge || return 1
  _clean_run uv cache clean || return 1
  _clean_run go clean -cache -testcache || return 1
  _clean_run trivy clean --scan-cache || return 1
  _clean_paths "$HOME/.npm/_npx" "$HOME/.bun/install/cache"
}

function _clean_editors {
  local code="$HOME/Library/Application Support/Code"
  _clean_paths "$code/Cache" "$code/CachedData" "$code/CachedExtensionVSIXs"
}

function _clean_deep {
  _clean_run brew cleanup --prune=all || return 1
  _clean_run brew autoremove || return 1
  _clean_run pnpm store prune || return 1
  _clean_run gem cleanup || return 1
  _clean_run go clean -modcache -fuzzcache || return 1
  _clean_run dotnet nuget locals all --clear || return 1
  _clean_run trivy clean --vuln-db --java-db --checks-bundle || return 1
  _clean_paths "$HOME/.cargo/registry/cache" "$HOME/.cargo/git/checkouts" \
    "$HOME/Library/Caches/ms-playwright" "$HOME/Library/Caches/JetBrains"
}

# Rust toolchains may be pinned by another project or by rustup overrides.
# Never change the default or pass an empty (all tools) selection to mise.
function _clean_tools {
  command -v mise >/dev/null 2>&1 || return 0
  setopt local_options pipe_fail
  local tools
  tools=$(mise ls --prunable --offline --json | jq -r 'keys[] | select(. != "rust" and . != "rustup")') || return 1
  if [[ -z "$tools" ]]; then
    echo "No unused non-Rust mise tools found."
    return 0
  fi
  if (( dry )); then
    mise prune --tools --dry-run "${(@f)tools}"
  else
    mise prune --tools --yes "${(@f)tools}"
  fi
}

function _clean_vm {
  if (( deep )) && command -v docker >/dev/null 2>&1; then
    if (( dry )); then
      echo "  Rancher Desktop: prune stopped containers, unused images, networks, build cache and anonymous volumes."
      _rd_docker system df || return 1
    else
      _rd_docker system prune --all --volumes --force || return 1
    fi
  fi
  if (( dry )); then
    echo "  Trim unused Rancher Desktop VM blocks if running."
  else
    _trim_rancher_disk
  fi
}

function _clean_free_kib {
  df -kP "$HOME" | awk 'NR == 2 {print $4}'
}

function clean {
  local -i deep=0 dry=0 failed=0 estimate=0
  local option group before after start finish
  for option in "$@"; do
    case "$option" in
      --deep) deep=1 ;;
      --dry-run) dry=1 ;;
      *) echo "Usage: clean [--dry-run] [--deep]" >&2; return 2 ;;
    esac
  done
  if (( dry )); then
    echo "Cleanup preview (no changes)"
  elif (( deep )) && ! _confirm "Remove unused packages, non-Rust tools, large caches and Rancher Desktop data including stopped containers and unused anonymous volumes?"; then
    echo "Cancelled."
    return 0
  fi

  local -a groups=(packages editors)
  (( deep )) && groups+=(deep tools)
  groups+=(vm)
  (( dry )) || start=$(_clean_free_kib)
  for group in "${groups[@]}"; do
    echo "==> $group"
    if (( dry )); then
      before=$estimate
    else
      before=$(_clean_free_kib)
    fi
    if ! "_clean_$group"; then
      echo "Cleanup failed in $group." >&2
      failed=1
    fi
    if (( dry )); then
      if [[ "$group" != tools && "$group" != vm ]]; then
        printf '  Measured cache paths: %.1f MiB\n' "$(( (estimate - before) / 1024.0 ))"
      fi
    else
      after=$(_clean_free_kib)
      if [[ $before == <-> && $after == <-> ]]; then
        printf '  Host free space change: %+.1f MiB\n' "$(( (after - before) / 1024.0 ))"
      fi
    fi
  done
  if (( dry )); then
    printf 'Estimated reclaimable: %.1f MiB from listed cache paths. Tool-managed and VM savings excluded.\n' "$(( estimate / 1024.0 ))"
  else
    finish=$(_clean_free_kib)
    if [[ $start == <-> && $finish == <-> ]]; then
      printf 'Total host free space change: %+.1f MiB\n' "$(( (finish - start) / 1024.0 ))"
    else
      echo "Host free space change unavailable." >&2
    fi
  fi
  return "$failed"
}
