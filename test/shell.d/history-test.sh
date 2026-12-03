#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

# Home folder history, against a fake Snapper tree: /home/.snapshots/N/{info.xml,snapshot}.
test_tmp=$(mktemp -d)
orphans=()
trap 'kill "${orphans[@]}" 2>/dev/null || true; chmod -R u+w "$test_tmp"; rm -rf "$test_tmp"' EXIT

# Nothing here may reach the real home or the real session: restores write only
# inside HOME, and a notification would otherwise land on the desktop.
export HOME="$test_tmp/home/ada"
export XDG_CONFIG_HOME="$test_tmp/xdg/config" XDG_DATA_HOME="$test_tmp/xdg/data"
export XDG_STATE_HOME="$test_tmp/xdg/state" XDG_CACHE_HOME="$test_tmp/xdg/cache"
export XDG_RUNTIME_DIR="$test_tmp/xdg/runtime"
export DBUS_SESSION_BUS_ADDRESS=disabled:
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR"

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

# A link inside a snapshot must not lead the reader into today's files, or out
# of the snapshot to the system's.
refusal() {
  "$history_command" "$@" --json 2>/dev/null | jq -r .error || true
}
mkdir -p "$mount/ada/live-only"
put "$mount/ada/live-only/today.txt" today 06
ln -s "$mount/ada/live-only" "$mount/.snapshots/1/snapshot/ada/linked"
assert_bash_equal "$(refusal preview "$mount/ada/linked/today.txt" --snapshot 1)" "not-found" \
  "history does not follow a link inside a snapshot to today's files"
ln -s /etc "$mount/.snapshots/1/snapshot/ada/system"
assert_bash_equal "$(refusal preview "$mount/ada/system/hostname" --snapshot 1)" "not-found" \
  "history does not follow a snapshot link into /etc"
assert_bash_equal "$(refusal restore "$mount/ada/system/hostname" --snapshot 1)" "not-found" \
  "history restores nothing through a snapshot link into /etc"
link=$("$history_command" restore "$mount/ada/system" --snapshot 1 --json | jq -r .restored)
[[ -L $link && $(readlink "$link") == "/etc" ]] || fail "history restores a link as a link, not what it points to" "$link"
pass "history restores a link as a link, not what it points to"

assert_bash_equal "$(refusal versions /etc/hostname)" "outside-home" "history refuses paths outside the home mount"
assert_bash_equal "$(refusal versions "$mount/ada/../../../../etc/hostname")" "outside-home" \
  "history refuses .. that climbs out of the home mount"
mkdir -p "$test_tmp/elsewhere"
ln -s "$test_tmp/elsewhere" "$mount/ada/away"
assert_bash_equal "$(refusal restore "$mount/ada/away/file" --snapshot 1)" "outside-home" \
  "history refuses a live link that leads out of the home mount"

# Another account's folder can be browsed, never restored into.
mkdir -p "$mount/grace" "$mount/.snapshots/1/snapshot/grace"
put "$mount/.snapshots/1/snapshot/grace/theirs.txt" theirs 07
assert_bash_equal "$(refusal restore "$mount/grace/theirs.txt" --snapshot 1)" "not-your-home" \
  "history restores only inside the caller's home"
assert_bash_equal "$(refusal restore "$HOME" --snapshot 1)" "not-your-home" \
  "history does not restore a copy of the home beside it"
ln -s "$mount/grace" "$HOME/to-grace"
assert_bash_equal "$(refusal restore "$HOME/to-grace/theirs.txt" --snapshot 1)" "not-your-home" \
  "history does not restore through a link into another home"
[[ -z $(find "$mount/grace" -mindepth 1) && -z $(find "$test_tmp/elsewhere" -mindepth 1) ]] ||
  fail "refused restores write nothing"
pass "refused restores write nothing"

# Names a shell or a line-based reader would split.
odd=$'it\'s "quoted"  and\nsplit.txt'
put "$mount/.snapshots/3/snapshot/ada/docs/$odd" odd 08
named=$("$history_command" restore "$mount/ada/docs/$odd" --snapshot 3 --json | jq -r .restored)
assert_bash_equal "$named" "$mount/ada/docs/"$'it\'s "quoted"  and\nsplit (restored 2026-12-01 03.00).txt' \
  "history restores a name with quotes, spaces and a newline"
assert_bash_equal "$(<"$named")" "odd" "history restores such a file's content"

# A dangling link already holding the restored name is neither followed nor replaced.
mkdir -p "$mount/.snapshots/3/snapshot/ada/trap"
put "$mount/.snapshots/3/snapshot/ada/trap/f" f 09
put "$mount/.snapshots/3/snapshot/ada/trap.txt" t 09
ln -s "$test_tmp/elsewhere/folder" "$mount/ada/trap (restored 2026-12-01 03.00)"
ln -s "$test_tmp/elsewhere/file" "$mount/ada/trap (restored 2026-12-01 03.00).txt"
for name in trap trap.txt; do
  "$history_command" restore "$mount/ada/$name" --snapshot 3 >/dev/null
done
[[ -L "$mount/ada/trap (restored 2026-12-01 03.00)" && -L "$mount/ada/trap (restored 2026-12-01 03.00).txt" ]] &&
  [[ -f "$mount/ada/trap (restored 2026-12-01 03.00 2)/f" && -f "$mount/ada/trap (restored 2026-12-01 03.00 2).txt" ]] &&
  [[ -z $(find "$test_tmp/elsewhere" -mindepth 1) ]] || fail "history steps past a dangling link at the restored name"
pass "history steps past a dangling link at the restored name"

# A restore stopped mid-copy leaves nothing under a restored name. The slow cp
# stands in for a large folder.
slow_bin="$test_tmp/slow-bin"
mkdir -p "$slow_bin" "$HOME/big" "$mount/.snapshots/3/snapshot/ada/big/inner"
put "$mount/.snapshots/3/snapshot/ada/big/inner/data" data 10
cat >"$slow_bin/cp" <<'STUB'
#!/bin/bash
echo partial >"${!#}/partial"
echo $$ >"$SLOW_CP"
exec sleep 30
STUB
chmod +x "$slow_bin/cp"
export SLOW_CP="$test_tmp/slow-cp.pid"

# interrupt SIGNAL: start a restore of big/ and signal it once cp is under way.
interrupt() {
  rm -f "$SLOW_CP"
  PATH="$slow_bin:$PATH" "$history_command" restore "$HOME/big" --snapshot 3 >/dev/null 2>&1 &
  local restorer=$!
  for _ in {1..200}; do
    [[ -s $SLOW_CP ]] && break
    sleep 0.05
  done
  [[ -s $SLOW_CP ]] || fail "the slow restore started"
  orphans+=("$(<"$SLOW_CP")")
  kill -"$1" "$restorer"
  wait "$restorer" 2>/dev/null || true
}
restored_big() {
  find "$HOME" -maxdepth 1 -name 'big (restored*'
}
staging() {
  find "$HOME" -maxdepth 1 -name '.restoring-*' ! -name .restoring-photos
}

# Someone's own folder that merely looks like ours.
mkdir "$HOME/.restoring-photos"
interrupt TERM
[[ -z $(restored_big) && -z $(staging) ]] || fail "a stopped restore leaves nothing behind" "$(ls -a "$HOME")"
pass "a stopped restore leaves nothing behind"

interrupt KILL
[[ -z $(restored_big) && -n $(staging) ]] || fail "a killed restore leaves only its staging folder" "$(ls -a "$HOME")"
pass "a killed restore leaves only its staging folder"
kill "${orphans[@]}" 2>/dev/null || true
chmod 500 "$mount/.snapshots/3/snapshot/ada/big"
whole=$("$history_command" restore "$HOME/big" --snapshot 3 --json | jq -r .restored)
assert_bash_equal "$(<"$whole/inner/data")" "data" "the next restore completes"
assert_bash_equal "$(stat -c %a "$whole")" "500" "a restored folder keeps a read-only mode"
[[ -z $(staging) && -d $HOME/.restoring-photos ]] || fail "the next restore clears our leftovers and nothing else" "$(ls -a "$HOME")"
pass "the next restore clears our leftovers and nothing else"

# The panel closes before a restore ends, so --notify reports it.
cat >"$slow_bin/omarchy-notification-send" <<'STUB'
#!/bin/bash
printf '%s\n' "$@" >"$NOTIFIED"
STUB
chmod +x "$slow_bin/omarchy-notification-send"
rm "$slow_bin/cp"
export NOTIFIED="$test_tmp/notified"
PATH="$slow_bin:$ROOT/bin:$PATH" "$history_command" restore "$HOME/docs/notes.txt" --snapshot 1 --notify >/dev/null
grep -qx 'Saved as notes (restored 2026-12-01 01.00).txt' "$NOTIFIED" && grep -qx "$HOME/docs" "$NOTIFIED" ||
  fail "a detached restore says where the copy is" "$(<"$NOTIFIED")"
PATH="$slow_bin:$ROOT/bin:$PATH" "$history_command" restore "$mount/grace/theirs.txt" --snapshot 1 --notify >/dev/null 2>&1 || true
grep -qx 'Could not restore theirs.txt' "$NOTIFIED" || fail "a detached restore reports a refusal" "$(<"$NOTIFIED")"
pass "a detached restore reports how it went"

# --- omarchy-history-setup ---

setup="$ROOT/bin/omarchy-history-setup"
export OMARCHY_HISTORY_HOME_MOUNT="$test_tmp/unset-up" OMARCHY_HISTORY_MARKER="$test_tmp/marker"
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
*"-c root get-config") echo "key,value"; echo "TIMELINE_CREATE,${ROOT_TIMELINE:-no}" ;;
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
if [[ $1 == "is-enabled" ]]; then
  [[ ${TIMER_ENABLED:-0} == "1" ]]
fi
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
  in_terminal() {
    HOME="$test_tmp/user" XDG_DATA_HOME="$test_tmp/user/.local/share" PATH="$fake_bin:$PATH" script -qec "$(printf '%q --yes' "$setup")" /dev/null </dev/null >"$test_tmp/setup.log" 2>&1
  }
  run_setup() {
    in_terminal ||
      fail "history setup succeeds in a terminal" "$(<"$test_tmp/setup.log")"
  }
  # With the shared timer still off, enabling it would start root's timeline too.
  if ROOT_TIMELINE=yes in_terminal; then
    fail "history setup stops when another config would start a timeline"
  fi
  ! grep -qE 'create-config|set-config .*TIMELINE|systemctl enable' <(grep -v '^ ' "$TEST_LOG") && [[ ! -e $OMARCHY_HISTORY_MARKER ]] ||
    fail "history setup changes nothing when it stops" "$(<"$TEST_LOG")"
  grep -q 'would also start timeline snapshots for: root' "$test_tmp/setup.log" || fail "history setup names the other config" "$(<"$test_tmp/setup.log")"
  pass "history setup stops before starting another config's timeline"
  : >"$TEST_LOG"

  run_setup
  ROOT_TIMELINE=yes TIMER_ENABLED=1 run_setup
  (( $(grep -c 'create-config' "$TEST_LOG") == 1 )) || fail "history setup creates the home config once" "$(<"$TEST_LOG")"
  (( $(grep -c ' create -c timeline' "$TEST_LOG") == 1 )) || fail "history setup takes a first snapshot once" "$(<"$TEST_LOG")"
  assert_bash_equal "$(<"$TEST_STATE.users")" "$(id -un)" "history setup grants the user read access once"
  assert_bash_equal "$(<"$OMARCHY_HISTORY_MARKER")" "home" "history setup records the config it manages"
  [[ -x $test_tmp/user/.local/share/folio/plugins/everest-history/browse ]] || fail "history setup adds the Files action"
  pass "history setup can run again without repeating itself"
fi
