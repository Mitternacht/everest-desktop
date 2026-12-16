"""Behavioral desktop smoke checks. Run only in the isolated VM's user manager."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import uuid


class SmokeFailure(Exception):
  pass


def run(arguments, **kwargs):
  return subprocess.run(arguments, text=True, capture_output=True, check=True, timeout=15, **kwargs).stdout.strip()


def hypr(*arguments):
  return run(["hyprctl", *arguments])


def query(name):
  return json.loads(hypr("-j", name))


def dispatch(expression):
  result = hypr("dispatch", expression)
  if result.strip() != "ok":
    raise SmokeFailure(f"dispatcher rejected {expression}: {result}")


def wait_for(description, predicate, timeout=6):
  deadline = time.monotonic() + timeout
  while time.monotonic() < deadline:
    result = predicate()
    if result:
      return result
    time.sleep(0.05)
  raise SmokeFailure(f"timed out waiting for {description}")


def geometry(window):
  return window["at"] + window["size"]


def same_geometry(left, right, tolerance=2):
  return all(abs(a - b) <= tolerance for a, b in zip(left, right))


class Smoke:
  def __init__(self, artifacts):
    self.repo = Path(__file__).resolve().parents[2]
    self.identity = f"everest-smoke-{os.getpid()}-{uuid.uuid4().hex[:8]}"
    self.artifacts = Path(artifacts) if artifacts else Path("/tmp/everest-desktop-smoke") / self.identity
    self.results = []
    self.processes = []
    self.original_windows = None
    self.original_active = None
    self.original_cursor = None
    self.allowed = False
    self.environment = os.environ.copy()
    self.environment["PATH"] = str(self.repo / "bin") + ":" + self.environment.get("PATH", "")
    self.started = time.monotonic()

  def record(self, name, passed, **evidence):
    self.results.append({"name": name, "passed": bool(passed), **evidence})
    if not passed:
      raise SmokeFailure(name)

  def capture(self, name):
    self.artifacts.mkdir(parents=True, exist_ok=True)
    target = self.artifacts / (name + ".png")
    run(["grim", "-t", "png", str(target)])
    return str(target)

  def clients(self):
    return query("clients")

  def owned(self):
    return [window for window in self.clients() if window.get("class", "").startswith(self.identity + "-")]

  def window(self, address):
    return next((window for window in self.clients() if window["address"] == address), None)

  def stable(self, address):
    previous = None
    count = 0
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
      current = self.window(address)
      if current and geometry(current) == previous:
        count += 1
      else:
        count = 0
      if count >= 4:
        # Reported goals settle before the visual animation does.
        time.sleep(0.25)
        return self.window(address)
      previous = geometry(current) if current else None
      time.sleep(0.05)
    raise SmokeFailure("window geometry did not settle")

  def guard(self):
    virtualizer = run(["systemd-detect-virt"])
    self.record("isolated QEMU/KVM guest", virtualizer in ("kvm", "qemu") and os.geteuid() != 0, virtualizer=virtualizer)
    expected = json.dumps(str(self.repo))
    response = hypr("eval", "assert(_G.omarchy_macos_desktop == true and package.loaded[\"default.hypr.macos\"] and package.loaded[\"default.hypr.macos\"].enabled == true and os.getenv(\"OMARCHY_PATH\") == " + expected + ", \"exact macOS source profile is inactive\")")
    self.record("exact macOS profile active", response == "ok", source=str(self.repo), response=response)
    errors = hypr("configerrors")
    self.record("configuration valid", errors == "", errors=errors)
    expected_options = {"input:touchpad:natural_scroll": True, "input:follow_mouse": 0,
                        "cursor:no_warps": True, "cursor:warp_on_change_workspace": 0}
    actual = {}
    for name in expected_options:
      option = json.loads(hypr("-j", "getoption", name))
      actual[name] = option["bool"] if "bool" in option else option.get("int")
    self.record("natural scrolling and click-focus input policy", actual == expected_options, options=actual)
    self.version = json.loads(hypr("-j", "version"))
    self.original_windows = {window["address"]: window for window in self.clients()}
    self.original_active = query("activewindow").get("address")
    self.original_cursor = query("cursorpos")
    self.workspace = query("activeworkspace")["id"]
    self.record("ordinary active workspace", self.workspace >= 1, workspace=self.workspace)
    self.allowed = True

  def launch(self, suffix):
    app_id = self.identity + "-" + suffix
    process = subprocess.Popen(["foot", "--app-id=" + app_id, "--title=Desktop smoke " + suffix,
                                "/bin/sh", "-c", "printf 'Desktop behavior smoke check\\n'; exec sleep 300"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    self.processes.append(process)
    window = wait_for("test terminal " + suffix, lambda: next((item for item in self.clients() if item.get("class") == app_id), None))
    return self.stable(window["address"])

  def fullscreen(self, address, mode, expected_state):
    dispatch(f'hl.dsp.window.fullscreen({{ mode = "{mode}", action = "toggle", window = "address:{address}" }})')
    wait_for(mode + " state", lambda: (self.window(address) or {}).get("fullscreen") == expected_state)
    return self.stable(address)

  def exercise(self):
    self.guard()
    first = self.launch("a")
    second = self.launch("b")
    tags = [{tag.rstrip("*") for tag in window.get("tags", [])} for window in (first, second)]
    self.record("ordinary windows open floating and tagged", all(window.get("floating") and window["workspace"]["id"] == self.workspace for window in (first, second))
                and all({"omarchy-floating-workspace", "omarchy-mode-floated"} <= item for item in tags),
                windows=[{"class": window["class"], "geometry": geometry(window), "tags": window.get("tags")} for window in (first, second)])
    dx, dy = second["at"][0] - first["at"][0], second["at"][1] - first["at"][1]
    self.record("new windows cascade without stacking at one origin", dx != 0 and dx == dy and dx % 24 == 0,
                displacement=[dx, dy], screenshot=self.capture("01-floating-cascade"))

    address = first["address"]
    before = geometry(self.stable(address))
    maximized = self.fullscreen(address, "maximized", 1)
    self.record("maximize expands the window", maximized["size"][0] >= first["size"][0] and maximized["size"][1] > first["size"][1],
                before=before, after=geometry(maximized), screenshot=self.capture("02-maximized"))
    restored = self.fullscreen(address, "maximized", 0)
    self.record("unmaximize restores floating geometry", restored["floating"] and same_geometry(geometry(restored), before),
                before=before, after=geometry(restored))
    full = self.fullscreen(address, "fullscreen", 2)
    self.record("fullscreen enters compositor fullscreen", full["fullscreen"] == 2 and full["size"][0] >= maximized["size"][0] and full["size"][1] >= maximized["size"][1],
                geometry=geometry(full), screenshot=self.capture("03-fullscreen"))
    restored = self.fullscreen(address, "fullscreen", 0)
    self.record("leaving fullscreen restores floating geometry", restored["floating"] and same_geometry(geometry(restored), before),
                before=before, after=geometry(restored))

    dispatch(f'hl.dsp.focus({{ window = "address:{address}" }})')
    run([str(self.repo / "bin/omarchy-hyprland-window-minimize"), address], env=self.environment)
    minimized = wait_for("hidden minimized window", lambda: (item if (item := self.window(address)) and item["workspace"]["name"] == "special:minimized" else None))
    minimized = self.stable(address)
    monitors = query("monitors")
    # clients.visible describes a mapped surface, even on an inactive workspace.
    # Rendering of a special workspace is governed by each monitor's selection.
    self.record("minimize hides the window and remembers its workspace", not minimized.get("pinned")
                and all(monitor.get("specialWorkspace", {}).get("name") != "special:minimized" for monitor in monitors)
                and query("activewindow").get("address") != address
                and f"omarchy-minimized-from-{self.workspace}" in minimized.get("tags", []) and query("activeworkspace")["id"] == self.workspace,
                window=minimized, active_special_workspaces=[monitor.get("specialWorkspace") for monitor in monitors], screenshot=self.capture("04-minimized"))
    target = f'window = "address:{address}"'
    dispatch(f'hl.dsp.window.set_prop({{ prop = "no_anim", value = "1", {target} }})')
    try:
      dispatch(f'hl.dsp.window.move({{ workspace = "{self.workspace}", {target} }})')
      dispatch(f'hl.dsp.focus({{ {target} }})')
      dispatch(f'hl.dsp.window.alter_zorder({{ mode = "top", {target} }})')
      restored = wait_for("Dock-style restore", lambda: (item if (item := self.window(address)) and item["workspace"]["id"] == self.workspace and item.get("visible") else None))
      restored = self.stable(address)
    finally:
      dispatch(f'hl.dsp.window.set_prop({{ prop = "no_anim", value = "unset", {target} }})')
    self.record("Dock-style native move restores and focuses the window", restored["floating"] and query("activewindow").get("address") == address
                and same_geometry(geometry(restored), before), before=before, after=geometry(restored), screenshot=self.capture("05-restored"))

    second = self.window(second["address"])
    cursor_before = query("cursorpos")
    dispatch(f'hl.dsp.focus({{ window = "address:{second["address"]}" }})')
    dispatch(f'hl.dsp.window.alter_zorder({{ mode = "top", window = "address:{second["address"]}" }})')
    dispatch(f'hl.dsp.focus({{ {target} }})')
    dispatch(f'hl.dsp.window.alter_zorder({{ mode = "top", {target} }})')
    self.record("application focus does not warp the pointer", query("cursorpos") == cursor_before, before=cursor_before, after=query("cursorpos"))
    # Choose a client-area point in B's exposed cascade strip while A is on top.
    a, b = restored, second
    point = next(((b["at"][0] + int(b["size"][0] * x), b["at"][1] + int(b["size"][1] * y))
                  for x in (0.01, 0.5, 0.99) for y in (0.01, 0.5, 0.99)
                  if not (a["at"][0] <= b["at"][0] + int(b["size"][0] * x) < a["at"][0] + a["size"][0]
                          and a["at"][1] <= b["at"][1] + int(b["size"][1] * y) < a["at"][1] + a["size"][1])), None)
    if point is None:
      raise SmokeFailure("no exposed second-window area for focus check")
    dispatch(f"hl.dsp.cursor.move({{ x = {point[0]}, y = {point[1]} }})")
    time.sleep(0.5)
    self.record("hovering another window preserves click focus", query("activewindow").get("address") == address,
                pointer=query("cursorpos"), hovered_class=second["class"], focused=query("activewindow").get("class"), screenshot=self.capture("06-click-focus"))
    self.record("configuration remains valid after behavior checks", hypr("configerrors") == "")

  def cleanup(self):
    if not self.allowed:
      return
    for window in self.owned():
      dispatch(f'hl.dsp.window.close({{ window = "address:{window["address"]}" }})')
    wait_for("owned test windows to close", lambda: not self.owned())
    for process in self.processes:
      try:
        process.wait(timeout=3)
      except subprocess.TimeoutExpired:
        process.terminate()
    remaining = {window["address"]: window for window in self.clients()}
    if self.original_active in remaining:
      dispatch(f'hl.dsp.focus({{ window = "address:{self.original_active}" }})')
    if self.original_cursor:
      dispatch(f'hl.dsp.cursor.move({{ x = {self.original_cursor["x"]}, y = {self.original_cursor["y"]} }})')
    self.record("existing windows preserved", all(address in remaining and same_geometry(geometry(window), geometry(remaining[address]))
                and window["workspace"] == remaining[address]["workspace"] and window["fullscreen"] == remaining[address]["fullscreen"]
                for address, window in self.original_windows.items()), preserved=list(self.original_windows))
    self.record("test windows cleaned up", not self.owned())

  def execute(self):
    failure = None
    try:
      self.exercise()
    except Exception as error:
      failure = str(error)
      if self.allowed:
        try:
          self.capture("failure")
        except Exception:
          pass
    finally:
      try:
        self.cleanup()
      except Exception as error:
        failure = (failure + "; " if failure else "") + "cleanup: " + str(error)
    result = {"ok": failure is None, "error": failure, "run": self.identity, "source": str(self.repo),
              "artifacts": str(self.artifacts), "elapsed_seconds": round(time.monotonic() - self.started, 2),
              "hyprland": getattr(self, "version", None), "checks": self.results}
    print(json.dumps(result, indent=2))
    return 0 if result["ok"] else 1


if __name__ == "__main__":
  arguments = argparse.ArgumentParser(description=__doc__)
  arguments.add_argument("--artifacts", help="new guest directory for state screenshots")
  sys.exit(Smoke(arguments.parse_args().artifacts).execute())
