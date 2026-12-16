"""Host-side QMP keyboard acceptance checks for the isolated desktop VM."""

import argparse
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import shlex
import subprocess
import sys
import time
import uuid

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("desktop_vm", Path(__file__).with_name("vm.py"))
controller = importlib.util.module_from_spec(spec)
spec.loader.exec_module(controller)


class KeyboardSmoke:
  def __init__(self, state, source, artifacts):
    self.vm = controller.Vm(state)
    self.source = source
    self.identity = "everest-keyboard-smoke-" + uuid.uuid4().hex[:8]
    self.artifacts = Path(artifacts).resolve() if artifacts else self.vm.state / self.identity
    self.checks = []
    self.allowed = False
    self.original_clients = {}

  def guest(self, *arguments):
    command = "systemd-run --user --quiet --wait --pipe -- " + shlex.join(arguments)
    result = subprocess.run(self.vm.ssh_args() + [command], capture_output=True, text=True, timeout=20)
    if result.returncode:
      raise RuntimeError(result.stderr.strip() or f"guest command exited {result.returncode}")
    return result.stdout.strip()

  def query(self, name):
    return json.loads(self.guest("hyprctl", "-j", name))

  def state(self):
    return self.query("hymission-overview-state")

  def evaluate(self, expression):
    response = self.guest("hyprctl", "eval", expression)
    if response != "ok":
      raise RuntimeError(response)

  def dispatch(self, expression):
    response = self.guest("hyprctl", "dispatch", expression)
    if response != "ok":
      raise RuntimeError(response)

  def key(self, code):
    with controller.Qmp(self.vm.qmp_path) as qmp:
      qmp.execute("send-key", {"keys": [{"type": "qcode", "data": code}], "hold-time": 80})
    time.sleep(0.2)

  def wait(self, predicate, timeout=4):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
      if predicate():
        return True
      time.sleep(0.08)
    return False

  def check(self, name, condition, **details):
    self.checks.append({"name": name, "passed": bool(condition), **details})

  def capture(self, name):
    self.artifacts.mkdir(parents=True, exist_ok=True)
    target = self.artifacts / (name + ".png")
    with contextlib.redirect_stdout(io.StringIO()):
      self.vm.screenshot(target)
    return str(target)

  def close(self):
    if self.state()["active"]:
      self.evaluate("hl.plugin.hymission.close()")
      if not self.wait(lambda: not self.state()["active"]):
        raise RuntimeError("overview cleanup timed out")
    time.sleep(0.35)

  def open(self):
    self.evaluate('hl.plugin.hymission.open("onlycurrentworkspace")')
    if not self.wait(lambda: self.state()["phase"] == "active"):
      raise RuntimeError("overview did not open")

  def focus(self, address):
    self.dispatch('hl.dsp.focus({ window = "address:' + address + '" })')

  def focus_workspace(self, workspace):
    self.dispatch('hl.dsp.focus({ workspace = "' + str(workspace) + '" })')
    if not self.wait(lambda: self.query("activeworkspace")["id"] == workspace):
      raise RuntimeError("workspace focus did not settle")
    time.sleep(0.35)

  def owned(self):
    return [client for client in self.query("clients") if client.get("class", "").startswith(self.identity + "-")]

  def search_layers(self):
    layers = self.query("layers")
    return [item for monitor in layers.values() for group in monitor.get("levels", {}).values() for item in group if item.get("namespace") == "hymission-search"]

  def guard(self):
    self.vm.load()
    self.vm.require_running()
    if self.guest("systemd-detect-virt") not in ("kvm", "qemu"):
      raise RuntimeError("keyboard checks require the isolated QEMU/KVM guest")
    self.evaluate("assert(_G.omarchy_macos_desktop == true and package.loaded['default.hypr.macos'] and package.loaded['default.hypr.macos'].overview_available and os.getenv('OMARCHY_PATH') == " + json.dumps(self.source) + ", 'exact macOS source profile is inactive')")
    if self.guest("hyprctl", "configerrors") or self.state()["active"]:
      raise RuntimeError("guest must start with valid configuration and a closed overview")
    if 99 in {workspace["id"] for workspace in self.query("workspaces")}:
      raise RuntimeError("private keyboard-test workspace 99 is already in use")
    self.original_clients = {client["address"]: client for client in self.query("clients")}
    self.original_active = self.query("activewindow").get("address")
    self.original_cursor = self.query("cursorpos")
    self.original_workspace = self.query("activeworkspace")["id"]
    if self.original_workspace < 1:
      raise RuntimeError("guest must start on an ordinary workspace")
    self.allowed = True

  def exercise(self):
    self.guard()
    self.focus_workspace(99)
    for suffix in ("a", "b"):
      command = shlex.join(["foot", "--app-id=" + self.identity + "-" + suffix,
                            "--title=Keyboard smoke " + suffix, "/bin/sleep", "300"])
      self.dispatch("hl.dsp.exec_cmd(" + json.dumps(command) + ")")
    if not self.wait(lambda: len(self.owned()) == 2):
      raise RuntimeError("owned test terminals did not open")
    clients = {client["address"]: client for client in self.owned()}
    first, second = list(clients)
    self.focus(first)
    self.key("f3")
    opened = self.wait(lambda: self.state()["phase"] == "active")
    self.check("F3 opens overview", opened)
    if not opened:
      raise RuntimeError("F3 open failed")
    self.key("f3")
    closed = self.wait(lambda: not self.state()["active"])
    self.check("F3 closes overview", closed, after=self.state(), screenshot=self.capture("01-f3-toggle"))
    self.close()

    # Use explicit opens for subsequent checks so a swallowed F3 release in
    # the baseline does not obscure independent navigation behavior.
    self.focus(first)
    self.open()
    windows = {window["address"]: window for window in self.state()["windows"]}
    first_rect, second_rect = (windows[address]["contentGeometry"] for address in (first, second))
    dx = (second_rect["x"] + second_rect["width"] / 2) - (first_rect["x"] + first_rect["width"] / 2)
    dy = (second_rect["y"] + second_rect["height"] / 2) - (first_rect["y"] + first_rect["height"] / 2)
    direction = ("right" if dx > 0 else "left") if abs(dx) > abs(dy) else ("down" if dy > 0 else "up")
    self.key(direction)
    self.key("ret")
    closed = self.wait(lambda: not self.state()["active"])
    actual = self.query("activewindow").get("address")
    self.check("overview arrow and Enter activate adjacent window", closed and actual == second,
               direction=direction, origin=first, expected=second, actual=actual)
    self.close()

    self.open()
    self.key("esc")
    self.check("Escape closes overview without search", self.wait(lambda: not self.state()["active"]))
    self.close()

    self.focus(first)
    self.open()
    self.check("search absent before slash", not self.search_layers(), screenshot=self.capture("02-overview-without-search"))
    self.key("slash")
    appeared = self.wait(lambda: bool(self.search_layers()))
    layers = self.search_layers()
    self.check("slash opens search below workspace strip", appeared and all(layer["y"] >= 180 for layer in layers),
               layers=layers, screenshot=self.capture("03-manual-search"))
    if not appeared:
      raise RuntimeError("manual search did not open")
    self.key("down")
    self.key("ret")
    closed = self.wait(lambda: not self.state()["active"])
    actual = self.query("activewindow").get("address")
    self.check("search Down and Enter activate next window", closed and actual == second, origin=first, expected=second, actual=actual)
    self.close()

    self.open()
    self.key("slash")
    if not self.wait(lambda: bool(self.search_layers())):
      raise RuntimeError("manual search did not reopen")
    self.key("esc")
    self.check("Escape closes search and overview", self.wait(lambda: not self.state()["active"] and not self.search_layers()))

  def cleanup(self):
    if not self.allowed:
      return
    self.close()
    self.focus_workspace(self.original_workspace)
    for client in self.owned():
      self.dispatch('hl.dsp.window.close({ window = "address:' + client["address"] + '" })')
    self.check("owned test windows closed", self.wait(lambda: not self.owned()))
    remaining = {client["address"]: client for client in self.query("clients")}
    if self.original_active in remaining:
      self.focus(self.original_active)
    self.dispatch("hl.dsp.cursor.move({ x = " + str(self.original_cursor["x"]) + ", y = " + str(self.original_cursor["y"]) + " })")
    self.check("existing windows preserved", all(address in remaining and all(before[key] == remaining[address][key]
               for key in ("at", "size", "workspace", "fullscreen")) for address, before in self.original_clients.items()))
    self.check("original workspace restored", self.query("activeworkspace")["id"] == self.original_workspace)
    self.check("configuration remains valid", self.guest("hyprctl", "configerrors") == "")

  def execute(self):
    error = None
    with self.vm.locked():
      try:
        self.exercise()
      except Exception as failure:
        error = str(failure)
      finally:
        try:
          self.cleanup()
        except Exception as failure:
          error = (error + "; " if error else "") + "cleanup: " + str(failure)
    result = {"ok": error is None and all(item["passed"] for item in self.checks), "error": error,
              "artifacts": str(self.artifacts), "checks": self.checks}
    print(json.dumps(result, indent=2))
    return 0 if result["ok"] else 1


if __name__ == "__main__":
  arguments = argparse.ArgumentParser(description=__doc__)
  arguments.add_argument("--state", default=str(Path(__file__).resolve().parents[2].parent / "vm"), help="existing controller state directory")
  arguments.add_argument("--guest-source", default="/home/omarchy/src/everest-desktop", help="exact active source checkout inside the VM")
  arguments.add_argument("--artifacts", help="new host directory for screenshots")
  options = arguments.parse_args()
  sys.exit(KeyboardSmoke(options.state, options.guest_source, options.artifacts).execute())
