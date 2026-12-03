"""Run everest_actions from outside the desktop.

One front door for omarchy-everest-action and omarchy-everest-mcp. Each
action in actions.json names its owner: the compositor's Lua module answers
through `hyprctl repl`, the shell's everest.actions target through
omarchy-shell, and host actions (window screenshots, typing) run here, in the
caller's own process. Every call answers with the same envelope:

  {"ok": true, "action": "windows.list", "result": ...}
  {"ok": false, "action": "windows.focus", "error": {"code": "not_found", "message": "..."}}
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

NAME = re.compile(r"^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$")
TIMEOUT = 10
TYPE_LIMIT = 4000
SCREENSHOT_WIDTH = 1600
# Captures are for the call that asked; older ones are cleared on the next.
CAPTURE_KEEP_SECONDS = 3600


class ActionError(Exception):
  def __init__(self, code: str, message: str):
    super().__init__(message)
    self.code = code
    self.message = message


def omarchy_path() -> Path:
  return Path(os.environ.get("OMARCHY_PATH") or "/usr/share/omarchy")


def load_catalog(path: Path | None = None) -> dict:
  path = path or omarchy_path() / "default/everest/actions.json"
  with open(path, encoding="utf-8") as handle:
    return json.load(handle)


def envelope(name: str, result=None) -> dict:
  return {"ok": True, "action": name, "result": result}


def failure(name: str, code: str, message: str) -> dict:
  return {"ok": False, "action": name, "error": {"code": code, "message": message}}


def lua_string(text: str) -> str:
  """A Lua long string holding text verbatim, at a level it cannot close early."""
  level = ""
  while f"]{level}]" in text:
    level += "="
  return f"[{level}[\n{text}]{level}]"


def validate(spec: dict, args: dict) -> dict:
  """The same checks the compositor and shell make, so a bad call fails here first."""
  fields = spec.get("args") or {}
  for key, value in list(args.items()):
    field = fields.get(key)
    if field is None:
      raise ActionError("invalid_args", f"unknown argument {key} for {spec['name']}")
    kind = field.get("type")
    if kind == "integer":
      if isinstance(value, str) and re.fullmatch(r"-?\d+", value):
        value = int(value)
      if isinstance(value, bool) or not isinstance(value, int):
        raise ActionError("invalid_args", f"{key} must be a whole number")
    elif kind == "boolean":
      if value in ("true", "false"):
        value = value == "true"
      if not isinstance(value, bool):
        raise ActionError("invalid_args", f"{key} must be true or false")
    elif kind == "string" and not isinstance(value, str):
      raise ActionError("invalid_args", f"{key} must be text")
    if "enum" in field and value not in field["enum"]:
      raise ActionError("invalid_args", f"{key} must be one of: {', '.join(field['enum'])}")
    args[key] = value
  for key, field in fields.items():
    if field.get("required") and key not in args:
      raise ActionError("invalid_args", f"{spec['name']} needs {key}")
  return args


def run_process(command: list[str], timeout: float = TIMEOUT, input_text: str | None = None) -> subprocess.CompletedProcess:
  try:
    # Window titles are whatever applications set, valid UTF-8 or not.
    return subprocess.run(command, capture_output=True, encoding="utf-8", errors="replace", timeout=timeout, input=input_text, check=False)
  except FileNotFoundError:
    raise ActionError("unavailable", f"{command[0]} is not installed") from None
  except subprocess.TimeoutExpired:
    raise ActionError("failed", f"{command[0]} did not answer within {timeout:g}s") from None


def parse_answer(name: str, text: str, source: str) -> dict:
  try:
    answer = json.loads(text)
  except json.JSONDecodeError:
    raise ActionError("unavailable", f"{source} gave no answer for {name}: {text.strip()[:300] or 'nothing'}") from None
  if not isinstance(answer, dict) or "ok" not in answer:
    raise ActionError("failed", f"{source} answered {name} with something other than an action result")
  return answer


class Desktop:
  """The running desktop's three owners of actions."""

  def __init__(self, catalog: dict | None = None):
    self.catalog = catalog if catalog is not None else load_catalog()
    self.actions = {action["name"]: action for action in self.catalog.get("actions", [])}

  # Transports ---------------------------------------------------------------

  def compositor(self, name: str, args: dict) -> dict:
    code = ("return (everest_actions or require(\"default.hypr.everest-actions\")).call("
            f"{lua_string(name)}, {lua_string(json.dumps(args))})")
    process = run_process(["hyprctl", "repl", code])
    output = process.stdout.strip()
    if process.returncode != 0 or output.startswith("error") or not output.startswith("{"):
      raise ActionError("unavailable", "The compositor did not run everest_actions: " + (output or process.stderr.strip() or "no answer")[:300])
    return parse_answer(name, output, "The compositor")

  def shell(self, name: str, args: dict) -> dict:
    process = run_process(["omarchy-shell", "everest.actions", "call", name, json.dumps(args)])
    if process.returncode != 0:
      raise ActionError("unavailable", "The shell did not answer: " + (process.stderr.strip() or process.stdout.strip() or "is it running?")[:300])
    return parse_answer(name, process.stdout.strip(), "The shell")

  # Host actions ---------------------------------------------------------------

  def window(self, ref: str | None) -> dict:
    if not ref or ref == "active":
      answer = self.compositor("windows.active", {})
      if not answer.get("ok"):
        raise ActionError(answer["error"]["code"], answer["error"]["message"])
      if not answer.get("result"):
        raise ActionError("not_found", "No window is focused")
      return answer["result"]
    answer = self.compositor("windows.list", {})
    if not answer.get("ok"):
      raise ActionError(answer["error"]["code"], answer["error"]["message"])
    for window in answer["result"]:
      if window.get("id") == ref:
        return window
    raise ActionError("not_found", f"No window {ref}")

  def capture_dir(self) -> Path:
    runtime = os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()
    directory = Path(runtime) / "everest" / "captures"
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(directory, 0o700)
    expired = time.time() - CAPTURE_KEEP_SECONDS
    for old in directory.glob("window-*.png"):
      try:
        if old.stat().st_mtime < expired:
          old.unlink()
      except OSError:
        pass
    return directory

  def screenshot(self, args: dict) -> dict:
    window = self.window(args.get("window"))
    if window.get("minimized"):
      raise ActionError("invalid_state", "The window is minimized; restore it with windows.restore first")
    width = args.get("max_width") or SCREENSHOT_WIDTH
    if width < 64:
      raise ActionError("invalid_args", "max_width must be at least 64")
    directory = self.capture_dir()
    path = directory / f"window-{window['stable_id']}-{time.strftime('%Y%m%d-%H%M%S')}.png"
    # The window's own buffer through its toplevel handle, never its area of
    # the screen: another window may lie over it. A window still settling
    # into a new size refuses the first capture, so give it a moment.
    for attempt in range(3):
      if attempt:
        time.sleep(0.25)
      process = run_process(["grim", "-T", str(window["stable_id"]), str(path)])
      if process.returncode == 0 and path.is_file() and path.stat().st_size > 0:
        break
    if process.returncode != 0 or not path.is_file() or path.stat().st_size == 0:
      path.unlink(missing_ok=True)
      raise ActionError("unavailable", "The window could not be captured: " + (process.stderr.strip() or "grim failed")[:300])
    os.chmod(path, 0o600)
    if shutil.which("magick"):
      run_process(["magick", str(path), "-resize", f"{width}x>", str(path)])
    size = self.png_size(path)
    return {"window": window, "path": str(path), "width": size[0], "height": size[1], "bytes": path.stat().st_size}

  @staticmethod
  def png_size(path: Path) -> tuple[int, int]:
    with open(path, "rb") as handle:
      header = handle.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
      return (0, 0)
    return (int.from_bytes(header[16:20], "big"), int.from_bytes(header[20:24], "big"))

  def type_text(self, args: dict) -> dict:
    text = args["text"]
    if not text:
      raise ActionError("invalid_args", "text is empty")
    if len(text) > TYPE_LIMIT:
      raise ActionError("invalid_args", f"text is longer than {TYPE_LIMIT} characters")
    # Read from stdin, so the text never shows in the process list.
    process = run_process(["wtype", "-"], input_text=text)
    if process.returncode != 0:
      raise ActionError("failed", "Typing failed: " + process.stderr.strip()[:300])
    return {"typed": len(text)}

  HOST = {"windows.screenshot": "screenshot", "input.type": "type_text"}

  # Entry point ----------------------------------------------------------------

  def run(self, name: str, args=None) -> dict:
    if not isinstance(name, str) or not NAME.match(name):
      return failure(str(name), "unknown_action", "Name an action, such as windows.list")
    spec = self.actions.get(name)
    if spec is None:
      return failure(name, "unknown_action", f"No action {name}; omarchy-everest-action list names them all")
    if args is None:
      args = {}
    if not isinstance(args, dict):
      return failure(name, "invalid_args", "Arguments must be a JSON object")
    try:
      validate(spec, args)
      owner = spec.get("owner")
      if owner == "compositor":
        return self.compositor(name, args)
      if owner == "shell":
        return self.shell(name, args)
      method = self.HOST.get(name)
      if owner == "host" and method:
        return envelope(name, getattr(self, method)(args))
      raise ActionError("unavailable", f"{name} has no implementation here")
    except ActionError as error:
      return failure(name, error.code, error.message)
