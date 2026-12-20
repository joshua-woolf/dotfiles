# Tests have a private home and no access to real tools through PATH.
emulate -R zsh
setopt err_exit no_unset
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-cleanup.XXXXXX")
trap '/bin/rm -rf -- "$sandbox"' EXIT
export HOME="$sandbox/home" CALLS="$sandbox/calls" FAIL_CALL=""
export DOCKER_CONTEXT=remote DOCKER_HOST=tcp://example.invalid
mkdir -p "$HOME/Library/Preferences" "$HOME/.npm/_npx" "$sandbox/bin"
db="$HOME/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2"
: > "$db"

cat > "$sandbox/bin/mock" <<'SH'
#!/bin/sh
name=${0##*/}
if [ "$name" = docker ]; then
  if [ "$1" != --host ] || [ "$2" != "unix://$HOME/.rd/docker.sock" ] ||
     [ -n "$DOCKER_CONTEXT$DOCKER_HOST" ]; then
    echo "UNSAFE docker $*" >> "$CALLS"
    exit 1
  fi
  shift 2
fi
call="$name $*"
printf '%s\n' "$call" >> "$CALLS"
[ "$call" != "$FAIL_CALL" ] || exit 1
case "$call" in
  "docker ps -aq") printf 'alpha\nbeta\n' ;;
  "docker volume ls -qf dangling=true") echo orphan ;;
  "du -sk "*) printf '2048\tcache\n' ;;
  "du -h "*) printf '1G\tdisk\n' ;;
  "df -kP "*) printf 'header\nvolume 100 80 20\n' ;;
  "mise ls --prunable --offline --json") echo '{"rust":[],"node":[]}' ;;
  "rustup "*) exit 1 ;;
esac
SH
chmod +x "$sandbox/bin/mock"
for name in sudo sqlite3 rm docker rdctl du df brew npm pnpm pip3 gem go dotnet uv mise trivy rustup softwareupdate; do
  ln -s mock "$sandbox/bin/$name"
done
# A mise shim (e.g. jq) cannot resolve its tool in the isolated home and PATH.
path=("${(@)path:#*/mise/shims}")
for name in cut awk env jq; do
  ln -s "$(command -v "$name")" "$sandbox/bin/$name"
done
path=("$sandbox/bin")
source "${0:A:h:h}/dotfiles/.config/zsh/functions.zsh"
cd "$HOME"

function fail_test {
  print -u2 -r -- "Maintenance test failed: $1"
  print -u2 -r -- "$(<"$CALLS")"
  print -u2 -r -- "$(<"$sandbox/output")"
  exit 1
}

function run_case {
  local expected=$1 actual=0
  shift
  : > "$CALLS"
  "$@" > "$sandbox/output" 2>&1 || actual=$?
  (( actual == expected )) || fail_test "$* returned $actual, expected $expected"
  [[ "$(<"$CALLS")" != *UNSAFE* ]] || fail_test "remote Docker command"
}

function called {
  /usr/bin/grep -Fqx -- "$1" "$CALLS" || fail_test "missing call to $1"
}

function forbidden {
  local word
  for word in "$@"; do
    [[ "$(<"$CALLS")" != *"$word"* ]] || fail_test "unexpected $word"
  done
}

for action in drm emptytrash; do
  run_case 0 "$action" <<< n
  [[ ! -s "$CALLS" ]] || fail_test "$action acted after cancellation"
  run_case 0 "$action" < /dev/null
  [[ ! -s "$CALLS" ]] || fail_test "$action acted without input"
done
run_case 0 drm <<< y
called "docker rm -f alpha beta"
called "docker system prune --volumes --force"
called "docker volume rm orphan"
FAIL_CALL="docker ps -aq" run_case 1 drm <<< y
forbidden "docker rm" "prune" "volume"
FAIL_CALL="docker rm -f alpha beta" run_case 1 drm <<< y
forbidden "prune" "volume"
FAIL_CALL="docker volume ls -qf dangling=true" run_case 1 drm <<< y
forbidden "volume rm"

run_case 0 emptytrash <<< Y
[[ "$(<"$CALLS")" == "sudo rm -rfv $HOME/.Trash"* ]] || fail_test "trash target"
called "sqlite3 $db delete from LSQuarantineEvent"
FAIL_CALL="sqlite3 $db delete from LSQuarantineEvent" run_case 1 emptytrash <<< y

trim="rdctl shell sudo -n fstrim /mnt/data"
run_case 0 clean
called "rm -rf -- $HOME/.npm/_npx $HOME/.bun/install/cache"
called "$trim"
forbidden "rustup" "mise prune" "docker " "autoremove" "-modcache"
[[ "$(<"$sandbox/output")" == *"Total host free space change"* ]] || fail_test "missing total"

run_case 0 clean --deep <<< n
[[ ! -s "$CALLS" ]] || fail_test "cancelled deep cleanup"
run_case 0 clean --deep --dry-run
called "docker system df"
called "mise prune --tools --dry-run node"
forbidden "rm " "autoremove" "system prune" "rustup" "--yes" "fstrim"
# The 2048 KiB fixture is 2 MiB. Match the shell's decimal separator.
expected_size=$(printf '%.1f MiB' 2)
[[ "$(<"$sandbox/output")" == *"Estimated reclaimable: $expected_size"* ]] || fail_test "bad estimate"
run_case 0 clean --deep <<< y
called "mise prune --tools --yes node"
forbidden "rustup" "rust@"
[[ "$(<"$CALLS")" == *"docker system prune --all --volumes --force"*"$trim"* ]] ||
  fail_test "expected Rancher trim after Docker prune"
FAIL_CALL="rdctl shell true" run_case 0 clean
forbidden "$trim"
FAIL_CALL="$trim" run_case 1 clean
FAIL_CALL="docker system prune --all --volumes --force" run_case 1 clean --deep <<< y
forbidden "$trim"
FAIL_CALL="mise ls --prunable --offline --json" run_case 1 clean --deep <<< y
forbidden "mise prune"
run_case 2 clean --unknown
[[ ! -s "$CALLS" ]] || fail_test "unknown option"

function ugr { print ugr >> "$CALLS" }
run_case 0 update --dry-run
called "mise upgrade --global --dry-run"
called "softwareupdate --list"
called "brew outdated --greedy"
forbidden "sudo" "brew update" "brew upgrade" "ugr"
run_case 0 update --project --dry-run
called "mise upgrade --no-global --dry-run"
forbidden "brew" "softwareupdate" "ugr"
run_case 0 update --project
called "mise upgrade --no-global"
forbidden "brew" "softwareupdate" "ugr"
FAIL_CALL="brew update" run_case 1 update
forbidden "brew upgrade"
called "ugr"
