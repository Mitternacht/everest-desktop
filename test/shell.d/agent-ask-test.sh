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
# Stand-ins for the agents themselves: the real omarchy-agent builds the command.
for agent in claude codex pi cursor-agent copilot grok agy qwen kilo opencode crush amp hermes; do
  cat >"$WORK/bin/$agent" <<'SH'
#!/bin/bash
printf '%s\0' "${0##*/}" "$@" >"$CLIP/agent"
SH
done
cat >"$WORK/bin/wl-copy" <<'SH'
#!/bin/bash
cat >"$CLIP/copied"
SH
chmod +x "$WORK/bin/"*

ask() {
  HOME="$WORK/home" CLIP="$WORK/clip" XDG_RUNTIME_DIR="$WORK/runtime" PATH="$WORK/bin:$ROOT/bin:$PATH" "$ROOT/bin/omarchy-agent-ask" "$@"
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
mkdir -p "$WORK/home/.config/omarchy/defaults"
default_agent() {
  echo "$1" >"$WORK/home/.config/omarchy/defaults/agent"
  rm -f "$WORK/clip/agent"
}
default_agent claude
ask --in-terminal "$context" >/dev/null || fail "the terminal step starts the agent"
tr '\0' '\n' <"$WORK/clip/agent" >"$WORK/clip/prompt"
grep -q start-marker "$WORK/clip/prompt" || fail "the prompt starts with the copied text"
if grep -q end-marker "$WORK/clip/prompt"; then
  fail "a long copy is cut in the prompt"
fi
grep -qF "$context/clipboard.txt" "$WORK/clip/prompt" || fail "the prompt says where the whole copy is"
pass "long clipboard text is cut in the prompt and kept whole on disk"

# The prompt quotes content the user didn't write, so no agent it starts may
# approve its own actions.
unsupervised='^(auto|never|bypassPermissions|--auto|--auto-approve|--approve-for-me|--yolo|--force|--trust|--allow-all.*|--dangerously.*)$'
for agent in claude codex pi cursor-agent copilot grok agy qwen kilo; do
  default_agent "$agent"
  ask --in-terminal "$context" >/dev/null || fail "$agent opens for a question"
  grep -qz start-marker "$WORK/clip/agent" || fail "$agent receives the prompt"
  # The words before the prompt are the flags it was started with.
  flags=$(tr '\0' '\n' <"$WORK/clip/agent" | sed '/^Explain this/,$d; s/^--prompt.*=.*$//')
  if grep -qE "$unsupervised" <<<"$flags"; then
    fail "$agent starts without auto-approval" "$flags"
  fi
  grep -qE '^(plan|--plan|read-only|read,grep,find,ls)$' <<<"$flags" || fail "$agent starts in a read-only or plan mode" "$flags"
done
pass "a question starts every supported agent read-only or in plan mode, with no auto-approval"

for agent in opencode crush amp hermes; do
  default_agent "$agent"
  rm -f "$WORK/clip/copied"
  if ask --in-terminal "$context" >/dev/null 2>&1; then
    fail "$agent, with no supervised mode, is refused"
  fi
  [[ ! -e $WORK/clip/agent && ! -e $WORK/clip/copied ]] || fail "$agent is neither started nor handed the prompt"
done
pass "an agent with no supervised mode is not started"

rm "$WORK/home/.config/omarchy/defaults/agent"
cat >"$WORK/bin/omarchy-shell" <<'SH'
#!/bin/bash
:
SH
chmod +x "$WORK/bin/omarchy-shell"
rm -f "$WORK/clip/copied"
ask --in-terminal "$context" >/dev/null || fail "with no default agent the panel opens"
[[ ! -e $WORK/clip/copied ]] || fail "with no default agent the prompt is not left to paste into an unsupervised one"
pass "with no default agent the prompt is not put on the clipboard"
