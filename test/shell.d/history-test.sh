#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# Home folder history, against a fake Snapper tree: /home/.snapshots/N/{info.xml,snapshot}.
test_tmp=$(mktemp -d)
trap 'chmod -R u+w "$test_tmp"; rm -rf "$test_tmp"' EXIT

export TZ=UTC
export OMARCHY_HISTORY_HOME_MOUNT="$test_tmp/home"
mount=$OMARCHY_HISTORY_HOME_MOUNT
history_command="$ROOT/bin/omarchy-history"

mkdir -p "$mount/ada/docs"

assert_bash_equal() {
  if [[ $1 == "$2" ]]; then
    pass "$3"
  else
    fail "$3" "expected: $2
     got: $1"
  fi
}

status=0
"$history_command" snapshots >/dev/null 2>&1 || status=$?
(( status == 3 )) || fail "history reports a home without snapshots as not set up" "exit $status"

snapshot() {
  local number=$1 hour=$2 tree="$mount/.snapshots/$1/snapshot"
  mkdir -p "$tree/ada/docs"
  printf '<?xml version="1.0"?>\n<snapshot>\n  <type>single</type>\n  <num>%s</num>\n  <date>2026-12-01 %s:00:00</date>\n  <cleanup>timeline</cleanup>\n</snapshot>\n' \
    "$number" "$hour" >"$mount/.snapshots/$number/info.xml"
}

# put FILE CONTENT MINUTE: a file with a fixed modification time, so copies of
# one version match across snapshots the way Btrfs snapshots do.
put() {
  printf '%s\n' "$2" >"$1"
  touch -d "2026-12-01 00:$3:00" "$1"
}

# notes.txt: "one" in 1 and 2, "two" in 3, gone in 4, "two" back in 5 and today.
for number in 1 2 3 4 5; do snapshot "$number" "0$number"; done
put "$mount/.snapshots/1/snapshot/ada/docs/notes.txt" one 01
put "$mount/.snapshots/2/snapshot/ada/docs/notes.txt" one 01
put "$mount/.snapshots/3/snapshot/ada/docs/notes.txt" two 02
put "$mount/.snapshots/5/snapshot/ada/docs/notes.txt" two 02
put "$mount/ada/docs/notes.txt" two 02

listed=$("$history_command" snapshots --json | jq -c '[.snapshots[] | [.number, .date]]')
assert_bash_equal "$listed" '[[5,"2026-12-01 05:00"],[4,"2026-12-01 04:00"],[3,"2026-12-01 03:00"],[2,"2026-12-01 02:00"],[1,"2026-12-01 01:00"]]' \
  "history lists snapshots newest first with their Snapper dates"

marked=$("$history_command" snapshots "$mount/ada/docs/notes.txt" --json | jq -c '[.snapshots[] | [.number, .exists, .changed]]')
assert_bash_equal "$marked" '[[5,true,true],[4,false,true],[3,true,true],[2,true,false],[1,true,true]]' \
  "history marks the snapshots where a path changed, appeared or went missing"

found=$("$history_command" versions "$mount/ada/docs/notes.txt" --json | jq -c '[.versions[] | [.snapshot, .snapshots, .current]]')
assert_bash_equal "$found" '[[5,[5],true],[3,[3],true],[2,[2,1],false]]' \
  "history groups identical copies into versions and splits them around a gap"

# A folder as it was: what has since gone or changed.
put "$mount/.snapshots/2/snapshot/ada/docs/old.md" old 03
states=$("$history_command" ls "$mount/ada/docs" --snapshot 2 --json | jq -c '[.entries[] | [.name, .state]]')
assert_bash_equal "$states" '[["notes.txt","changed"],["old.md","deleted"]]' \
  "history lists a folder in a snapshot against today"

restored=$("$history_command" restore "$mount/ada/docs/notes.txt" --snapshot 2 --json | jq -r .restored)
assert_bash_equal "$restored" "$mount/ada/docs/notes (restored 2026-12-01 02.00).txt" "history names a restored file after its snapshot, keeping the extension"
assert_bash_equal "$(<"$restored")" "one" "history restores that snapshot's content"
assert_bash_equal "$(<"$mount/ada/docs/notes.txt")" "two" "history never writes over the original"

put "$restored" edited 04
again=$("$history_command" restore "$mount/ada/docs/notes.txt" --snapshot 2 --json | jq -r .restored)
assert_bash_equal "$again" "$mount/ada/docs/notes (restored 2026-12-01 02.00 2).txt" "a second restore takes the next free name"
assert_bash_equal "$(<"$restored")" "edited" "an earlier restore is left alone"

# Folders and dotfiles have no extension to keep; a deleted folder comes back whole, read-only files included.
mkdir -p "$mount/.snapshots/3/snapshot/ada/site.v2/css"
put "$mount/.snapshots/3/snapshot/ada/site.v2/css/a.css" body 05
put "$mount/.snapshots/3/snapshot/ada/.env" secret 05
chmod 500 "$mount/.snapshots/3/snapshot/ada/site.v2/css"
folder=$("$history_command" restore "$mount/ada/site.v2" --snapshot 3 --json | jq -r .restored)
assert_bash_equal "$folder" "$mount/ada/site.v2 (restored 2026-12-01 03.00)" "history restores a folder under its whole name"
assert_bash_equal "$(<"$folder/css/a.css")" "body" "history restores a folder's contents"
dotfile=$("$history_command" restore "$mount/ada/.env" --snapshot 3 --json | jq -r .restored)
assert_bash_equal "$dotfile" "$mount/ada/.env (restored 2026-12-01 03.00)" "history treats a dotfile's name as all stem"

# A link inside a snapshot must not lead the reader into today's files.
mkdir -p "$mount/ada/live-only"
put "$mount/ada/live-only/today.txt" today 06
ln -s "$mount/ada/live-only" "$mount/.snapshots/1/snapshot/ada/linked"
status=0
"$history_command" preview "$mount/ada/linked/today.txt" --snapshot 1 >/dev/null 2>&1 || status=$?
(( status != 0 )) || fail "history does not follow a link inside a snapshot out of it"
pass "history does not follow a link inside a snapshot out of it"

outside=$("$history_command" versions /etc/hostname --json | jq -r .error || true)
assert_bash_equal "$outside" "outside-home" "history refuses paths outside the home mount"

# --- omarchy-history-setup ---

setup="$ROOT/bin/omarchy-history-setup"
export OMARCHY_HISTORY_HOME_MOUNT="$test_tmp/unset-up"
mkdir -p "$OMARCHY_HISTORY_HOME_MOUNT"
fake_bin="$test_tmp/bin"
mkdir -p "$fake_bin" "$test_tmp/user"

cat >"$fake_bin/stat" <<'STUB'
#!/bin/bash
case "$*" in
"-f -c %T "*) echo "${FAKE_FS:-btrfs}" ;;
"-c %i "*) echo "${FAKE_INODE:-256}" ;;
*) exec /usr/bin/stat "$@" ;;
esac
STUB
cat >"$fake_bin/sudo" <<'STUB'
#!/bin/bash
[[ $1 == "-v" ]] && exit 0
exec "$@"
STUB
cat >"$fake_bin/snapper" <<'STUB'
#!/bin/bash
printf 'snapper %s\n' "$*" >>"$TEST_LOG"
case "$*" in
*list-configs*) echo "config,subvolume"; echo "root,/"; [[ -f $TEST_STATE ]] && echo "home,$OMARCHY_HISTORY_HOME_MOUNT" ;;
*create-config*) touch "$TEST_STATE" ;;
*get-config*) echo "key,value"; [[ -f $TEST_STATE.users ]] && echo "ALLOW_USERS,$(<"$TEST_STATE.users")" ;;
*set-config*) for argument; do [[ $argument == ALLOW_USERS=* ]] && echo "${argument#*=}" >"$TEST_STATE.users"; done ;;
*" list --columns number") echo "number"; echo 0; [[ -f $TEST_STATE.snapshot ]] && echo 1 ;;
*" create "*) touch "$TEST_STATE.snapshot" ;;
esac
exit 0
STUB
cat >"$fake_bin/systemctl" <<'STUB'
#!/bin/bash
printf 'systemctl %s\n' "$*" >>"$TEST_LOG"
STUB
chmod +x "$fake_bin"/*

export TEST_LOG="$test_tmp/calls.log" TEST_STATE="$test_tmp/snapper-state"
: >"$TEST_LOG"

for case_env in "FAKE_FS=ext2/ext3" "FAKE_INODE=1234"; do
  status=0
  output=$(env "$case_env" PATH="$fake_bin:$PATH" "$setup" --yes 2>&1) || status=$?
  (( status != 0 )) && [[ $output == *"Btrfs subvolume"* && ! -s $TEST_LOG ]] ||
    fail "history setup explains and changes nothing where home is not a Btrfs subvolume ($case_env)" "$output"
done
pass "history setup explains and changes nothing where home is not a Btrfs subvolume"

status=0
output=$(PATH="$fake_bin:$PATH" "$setup" --yes </dev/null 2>&1) || status=$?
(( status != 0 )) && [[ $output == *"in a terminal"* && ! -s $TEST_LOG ]] || fail "history setup refuses to run without a terminal" "$output"
pass "history setup refuses to run without a terminal"

if (( EUID != 0 )); then
  run_setup() {
    HOME="$test_tmp/user" PATH="$fake_bin:$PATH" script -qec "$(printf '%q --yes' "$setup")" /dev/null </dev/null >"$test_tmp/setup.log" 2>&1 ||
      fail "history setup succeeds in a terminal" "$(<"$test_tmp/setup.log")"
  }
  run_setup
  run_setup
  (( $(grep -c 'create-config' "$TEST_LOG") == 1 )) || fail "history setup creates the home config once" "$(<"$TEST_LOG")"
  (( $(grep -c ' create -c timeline' "$TEST_LOG") == 1 )) || fail "history setup takes a first snapshot once" "$(<"$TEST_LOG")"
  assert_bash_equal "$(<"$TEST_STATE.users")" "$(id -un)" "history setup grants the user read access once"
  [[ -x $test_tmp/user/.local/share/folio/plugins/everest-history/browse ]] || fail "history setup adds the Files action"
  pass "history setup can run again without repeating itself"
fi
