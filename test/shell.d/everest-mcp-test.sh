#!/bin/bash

# omarchy-everest-mcp over stdio against a stand-in desktop: what an agent may
# do is decided by the user's access file, and nothing refused reaches the
# desktop.

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

require_command python3

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/runtime"

cat >"$WORK/bin/hyprctl" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >>"$CALLS"
case "$*" in
*spaces.list*)
  # A window title that is not UTF-8.
  printf '{"ok":true,"action":"spaces.list","result":[{"name":"caf\xe9 \xff"}]}\n'
  ;;
*windows.active*)
  echo '{"ok":true,"action":"windows.active","result":{"id":"0xaa","stable_id":"18000001","app":"foot","title":"build"}}'
  ;;
*)
  echo '{"ok":true,"action":"stand-in","result":[]}'
  ;;
esac
SH
cat >"$WORK/bin/omarchy-shell" <<'SH'
#!/bin/bash
printf 'shell %s\n' "$*" >>"$CALLS"
echo '{"ok":true,"action":"stand-in","result":{"panel":"omarchy.audio","open":true}}'
SH
cat >"$WORK/bin/grim" <<'SH'
#!/bin/bash
printf 'grim %s\n' "$*" >>"$CALLS"
# The smallest valid PNG, 1x1.
base64 -d <<<'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' >"${@: -1}"
SH
cat >"$WORK/bin/magick" <<'SH'
#!/bin/bash
:
SH
cat >"$WORK/bin/wtype" <<'SH'
#!/bin/bash
printf 'wtype %s <%s>\n' "$*" "$(cat)" >>"$CALLS"
SH
cat >"$WORK/bin/omarchy-notification-send" <<'SH'
#!/bin/bash
printf 'notify\n' >>"$CALLS"
SH
cat >"$WORK/bin/codex" <<'SH'
#!/bin/bash
# As `codex mcp add` leaves its config: the new server's table, among others.
printf '[mcp_servers.everest]\ncommand = "omarchy-everest-mcp"\n\n[mcp_servers.other]\ncommand = "true"\n' >"$CODEX_HOME/config.toml"
SH
chmod +x "$WORK/bin/"*

mkdir -p "$WORK/codex"
CODEX_HOME="$WORK/codex" PATH="$WORK/bin:$ROOT/bin:$PATH" omarchy-everest-mcp install codex || fail "registering with Codex succeeds"
python3 -c '
import sys, tomllib
config = tomllib.load(open(sys.argv[1], "rb"))["mcp_servers"]
assert "HYPRLAND_INSTANCE_SIGNATURE" in config["everest"]["env_vars"] and "env_vars" not in config["other"]
' "$WORK/codex/config.toml" || fail "Codex is told to forward the desktop session to the Everest server only"
pass "Codex is told to forward the desktop session to the Everest server only"

WORK="$WORK" PATH="$WORK/bin:$ROOT/bin:$PATH" python3 - <<'PY'
import json
import os
import subprocess
import sys
import time
from pathlib import Path

root = Path(os.environ["OMARCHY_PATH"])
work = Path(os.environ["WORK"])


def check(ok, message, detail=""):
  if not ok:
    print(detail, file=sys.stderr)
    print(f"not ok - {message}", file=sys.stderr)
    sys.exit(1)
  print(f"ok - {message}")


def session(requests, access=None):
  home = work / f"home{time.monotonic_ns()}"
  (home / ".config/omarchy/everest").mkdir(parents=True)
  if access is not None:
    (home / ".config/omarchy/everest/agent-access.json").write_text(access)
  calls = home / "calls"
  calls.touch()
  env = dict(os.environ, HOME=str(home), CALLS=str(calls), XDG_RUNTIME_DIR=str(work / "runtime"))
  lines = []
  for number, (method, params) in enumerate(requests, 1):
    lines.append(json.dumps({"jsonrpc": "2.0", "id": number, "method": method, "params": params}))
  stdin = "\n".join(lines[:1] + ['{"jsonrpc":"2.0","method":"notifications/initialized"}'] + lines[1:] + ["not json"]) + "\n"
  process = subprocess.run([str(root / "bin/omarchy-everest-mcp")], input=stdin, capture_output=True, text=True, env=env, timeout=30)
  check(process.returncode == 0, "the server ends cleanly when its input closes", process.stderr)
  replies = [json.loads(line) for line in process.stdout.splitlines()]
  log = home / ".local/state/omarchy/everest/agent-actions.log"
  return replies, calls.read_text(), log.read_text() if log.exists() else "", process.stderr


def call(name, **arguments):
  return ("tools/call", {"name": name, "arguments": arguments})


INIT = ("initialize", {"protocolVersion": "2025-06-18", "clientInfo": {"name": "tester"}})

replies, calls, log, _ = session([
  INIT, ("tools/list", {}), call("windows_close", window="0xaa"), call("input_type", text="s3cret"),
  call("apps_launch", app="foot"), call("notifications_set_dnd", on=True), call("windows_list"),
  call("panels_open", panel="omarchy.audio"), call("windows_screenshot"), call("windows_tile", region="middle"),
  call("notifications_recent"), call("spaces_list"),
])
check(len(replies) == 13, "every request is answered once and the notification is not", json.dumps(replies)[:600])
check(replies[0]["result"]["protocolVersion"] == "2025-06-18", "the client's protocol version is agreed")
check(replies[-1]["error"]["code"] == -32700, "a line that is not JSON is a parse error")
tools = {tool["name"] for tool in replies[1]["result"]["tools"]}
risky = {"windows_screenshot", "notifications_recent", "windows_close", "apps_quit", "apps_launch", "input_type", "input_shortcut", "dock_pin", "dock_unpin", "notifications_set_dnd", "notifications_clear"}
check(not tools & risky, "closing, launching, input and settings tools are not offered by default", str(tools & risky))
check({"windows_list", "windows_tile", "panels_open"} <= tools, "reading, arranging and panels are offered by default")
for reply in replies[2:6]:
  check(reply["result"]["isError"] and reply["result"]["content"][0]["text"].startswith("denied"), "a switched-off tool is refused")
check("windows.close" not in calls and "wtype" not in calls and "apps.launch" not in calls and "set_dnd" not in calls,
      "refused calls never reach the desktop", calls)
check(not replies[6]["result"]["isError"] and "hyprctl" not in calls.split("\n")[0] and "windows.list" in calls,
      "window actions go to the compositor")
check("shell everest.actions call panels.open" in calls, "panel actions go to the shell")
for reply in (replies[8], replies[10]):
  check(reply["result"]["content"][0]["text"].startswith("denied"), "screenshots and notifications are refused until switched on")
check("grim" not in calls and "notifications.recent" not in calls, "nothing is captured or read by default", calls)
check(not replies[11]["result"]["isError"] and "caf\ufffd" in replies[11]["result"]["content"][0]["text"],
      "a title that is not UTF-8 is answered with replacement characters", json.dumps(replies[11])[:400])

replies_on, calls_on, _, _ = session([INIT, call("windows_screenshot")], access='{"capabilities": {"capture": true}}')
shot = replies_on[1]["result"]
check(not shot["isError"] and shot["content"][0]["type"] == "image" and "grim -T 18000001" in calls_on,
      "a window screenshot is the window's own buffer, returned as an image", json.dumps(shot)[:400])
check(replies[9]["result"]["content"][0]["text"].startswith("invalid_args"), "arguments are checked before anything runs")
check("s3cret" not in log and '"input.type"' in log and '"denied"' in log, "the log records calls but never typed text", log)

replies, calls, log, _ = session([INIT, ("tools/list", {}), call("input_type", text="hello"), call("windows_close", window="0xaa")],
                                 access='{"capabilities": {"input": true, "close": "yes", "arrange": false}}')
tools = {tool["name"] for tool in replies[1]["result"]["tools"]}
check("input_type" in tools and "windows_close" not in tools and "windows_tile" not in tools,
      "only a literal true switches a capability on, and false switches a default off", str(sorted(tools)))
check("wtype - <hello>" in calls, "typed text goes to wtype on stdin, not in its arguments", calls)
check("hello" not in log and '"text_length": 5' in log, "an allowed typing is logged by length only", log)

replies, calls, _, stderr = session([INIT, ("tools/list", {})], access='{"capabilities": {"input": true},')
check("input_type" not in {tool["name"] for tool in replies[1]["result"]["tools"]} and "not valid JSON" in stderr,
      "a broken access file leaves everything risky off and says so", stderr)
PY
