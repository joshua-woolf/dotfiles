# Run with zsh -f. Only the temporary home and mock call log may be changed.
emulate -R zsh
setopt err_exit no_unset
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-cleanup.XXXXXX")
trap '/bin/rm -rf -- "$sandbox"' EXIT
export HOME="$sandbox/home" CALLS="$sandbox/calls" FAIL_CALL=""
mkdir -p "$HOME/Library/Preferences" "$sandbox/bin"
db="$HOME/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2"
: > "$db"

# Use executable mocks so commands launched by xargs are isolated too.
cat > "$sandbox/bin/mock" <<'SH'
#!/bin/sh
call="${0##*/} $*"
printf '%s\n' "$call" >> "$CALLS"
[ "$call" != "$FAIL_CALL" ] || exit 1
case "$call" in
  "docker ps -aq") printf 'alpha\nbeta\n' ;;
  "docker volume ls -qf dangling=true") echo orphan ;;
  "rustup show active-toolchain") echo "1.90.0-test (default)" ;;
  "rustup toolchain list") printf '1.89.0-test\n1.90.0-test (active)\n' ;;
  "jq -r .[].version") printf '1.89.0\n1.90.0\n' ;;
  "du -h "*) printf '1G\tdisk\n' ;;
esac
SH
chmod +x "$sandbox/bin/mock"
for name in sudo sqlite3 rm docker rdctl du brew npm pnpm pip3 gem go dotnet uv mise trivy rustup jq; do
  ln -s mock "$sandbox/bin/$name"
done
ln -s /usr/bin/xargs "$sandbox/bin/xargs"
ln -s /usr/bin/cut "$sandbox/bin/cut"
path=("$sandbox/bin")
source "${0:A:h:h}/dotfiles/.config/zsh/functions.zsh"
cd "$HOME"

function fail_test {
  print -u2 -r -- "Cleanup test failed: $1"
  print -u2 -r -- "$(<"$CALLS")"
  exit 1
}

function run_case {
  local expected=$1 actual=0
  shift
  : > "$CALLS"
  "$@" >/dev/null 2>&1 || actual=$?
  (( actual == expected )) || fail_test "$* returned $actual, expected $expected"
}

function called {
  /usr/bin/grep -Fqx -- "$1" "$CALLS" || fail_test "missing call to $1"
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

run_case 0 emptytrash <<< Y
[[ "$(<"$CALLS")" == "sudo rm -rfv $HOME/.Trash"* ]] || fail_test "trash target"
called "sqlite3 $db delete from LSQuarantineEvent"
FAIL_CALL="sqlite3 $db delete from LSQuarantineEvent" run_case 1 emptytrash <<< y

run_case 0 clean
called "rm -rf -- $HOME/.npm/_npx"
called "rustup toolchain uninstall 1.89.0-test"
called "mise uninstall rust@1.89.0"
[[ "$(<"$CALLS")" != *"uninstall "*"1.90.0"* ]] || fail_test "removed active Rust"
trim="rdctl shell sudo -n fstrim /mnt/data"
[[ "$(<"$CALLS")" == *"docker system prune --all --volumes --force"*"$trim"* ]] ||
  fail_test "expected Rancher trim after Docker prune"

FAIL_CALL="rdctl shell true" run_case 0 clean
[[ "$(<"$CALLS")" != *"$trim"* ]] || fail_test "trimmed an unavailable VM"
FAIL_CALL="$trim" run_case 1 clean
FAIL_CALL="rustup show active-toolchain" run_case 0 clean
[[ "$(<"$CALLS")" != *"uninstall "* ]] || fail_test "removed Rust without an active toolchain"
