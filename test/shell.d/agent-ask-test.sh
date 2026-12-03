#!/bin/bash

# omarchy-agent-ask: what reaches the agent from the clipboard.

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/runtime"

cat >"$WORK/bin/wl-paste" <<'SH'
#!/bin/bash
if [[ $* == "--list-types" ]]; then
  cat "$CLIP/types"
else
  cat "$CLIP/data"
fi
SH
cat >"$WORK/bin/omarchy-launch-tui" <<'SH'
#!/bin/bash
printf '%s\n' "$@" >"$CLIP/launched"
SH
cat >"$WORK/bin/omarchy-notification-send" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$CLIP/notified"
SH
cat >"$WORK/bin/omarchy-agent" <<'SH'
#!/bin/bash
printf '%s' "${@: -1}" >"$CLIP/prompt"
SH
chmod +x "$WORK/bin/"*

ask() {
  CLIP="$WORK/clip" XDG_RUNTIME_DIR="$WORK/runtime" PATH="$WORK/bin:$ROOT/bin:$PATH" "$ROOT/bin/omarchy-agent-ask" "$@"
}

mkdir -p "$WORK/clip"
printf 'text/plain\nx-kde-passwordManagerHint\n' >"$WORK/clip/types"
printf 'correct-horse-battery' >"$WORK/clip/data"
if ask clipboard; then
  fail "a password manager's copy is refused"
fi
[[ ! -e $WORK/clip/launched ]] || fail "a password manager's copy opens no agent"
if grep -rq correct-horse-battery "$WORK/runtime"; then
  fail "a password manager's copy is never written down"
fi
pass "a password manager's copy never reaches the agent"

printf 'text/plain\n' >"$WORK/clip/types"
{ printf 'start-marker\n'; head -c 20000 /dev/zero | tr '\0' x; printf '\nend-marker\n'; } >"$WORK/clip/data"
ask clipboard || fail "clipboard text opens the agent"
context=$(tail -n 1 "$WORK/clip/launched")
grep -qx -- "--app-id=org.omarchy.agent-ask" "$WORK/clip/launched" || fail "the question opens in its own terminal window"
cmp -s "$context/clipboard.txt" "$WORK/clip/data" || fail "the whole clipboard is kept for the agent to read"
[[ $(stat -c %a "$context") == "700" ]] || fail "the context is private to the user"
ask --in-terminal "$context" >/dev/null || fail "the terminal step starts the agent"
grep -q start-marker "$WORK/clip/prompt" || fail "the prompt starts with the copied text"
if grep -q end-marker "$WORK/clip/prompt"; then
  fail "a long copy is cut in the prompt"
fi
grep -qF "$context/clipboard.txt" "$WORK/clip/prompt" || fail "the prompt says where the whole copy is"
pass "long clipboard text is cut in the prompt and kept whole on disk"
