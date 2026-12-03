#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

tmp_dir=$(mktemp -d)
trap 'rm -rf "${tmp_dir:?}"' EXIT

mkdir -p "$tmp_dir/bin"

cat >"$tmp_dir/bin/hyprctl" <<'STUB'
#!/bin/bash
case "$1" in
monitors) echo '[{"name":"eDP-1","focused":true,"activeWorkspace":{"id":2}}]' ;;
clients) cat "$CLIENTS" ;;
--batch) printf '%s\n' "$2" | tr ';' '\n' >"$BATCH" ;;
esac
STUB
chmod +x "$tmp_dir/bin/hyprctl"
export PATH="$tmp_dir/bin:$ROOT/bin:$PATH" CLIENTS="$tmp_dir/clients" BATCH="$tmp_dir/batch"

# One window shows; another was minimized by hand and must stay put either way.
cat >"$CLIENTS" <<'JSON'
[{"address":"0xa","mapped":true,"pinned":false,"focusHistoryID":0,"workspace":{"id":2,"name":"2"},"tags":[]},
 {"address":"0xf","mapped":true,"pinned":false,"focusHistoryID":1,"workspace":{"id":-98,"name":"special:minimized"},"tags":["omarchy-minimized-from-2"]}]
JSON
"$ROOT/bin/omarchy-hyprland-show-desktop"
grep -q 'special:minimized.*address:0xa' "$BATCH" || fail "show desktop puts the visible window away" "$(<"$BATCH")"
if grep -q 'address:0xf' "$BATCH"; then
  fail "show desktop leaves a minimized window alone" "$(<"$BATCH")"
fi
pass "show desktop puts away the workspace's windows"

cat >"$CLIENTS" <<'JSON'
[{"address":"0xa","mapped":true,"pinned":false,"focusHistoryID":0,"workspace":{"id":-98,"name":"special:minimized"},"tags":["omarchy-minimized-from-2","omarchy-show-desktop"]},
 {"address":"0xb","mapped":true,"pinned":false,"focusHistoryID":2,"workspace":{"id":-98,"name":"special:minimized"},"tags":["omarchy-minimized-from-2","omarchy-show-desktop"]},
 {"address":"0xf","mapped":true,"pinned":false,"focusHistoryID":1,"workspace":{"id":-98,"name":"special:minimized"},"tags":["omarchy-minimized-from-2"]}]
JSON
"$ROOT/bin/omarchy-hyprland-show-desktop"
moved=$(grep 'workspace = "2", follow' "$BATCH" | grep -o 'address:0x[a-f]' | tr '\n' ' ')
[[ $moved == "address:0xb address:0xa " ]] || fail "show desktop brings back only its own windows, last used on top" "$(<"$BATCH")"
pass "show desktop restores what it put away"
