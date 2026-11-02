"""Host QMP acceptance for the opt-in application switcher in an existing development VM."""

import argparse
import importlib.util
import json
from pathlib import Path
import shlex
import sys
import time
import uuid

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("desktop_keyboard_smoke", Path(__file__).with_name("keyboard-smoke.py"))
keyboard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(keyboard)


class AppSwitcherSmoke(keyboard.KeyboardSmoke):
  WORKSPACE = 96
  OTHER_WORKSPACE = 95

  def __init__(self, state, source, artifacts):
    super().__init__(state, source, artifacts)
    self.identity = "everest-switcher-" + uuid.uuid4().hex[:8]
    self.artifacts = Path(artifacts).resolve() if artifacts else self.vm.state / self.identity
    self.addresses = set()
    self.held = set()
    self.directory = None
    self.test_menu_opened = False
    self.test_apps_opened = False
    self.special_workspace = self.identity + "-special"

  def ipc(self, action):
    return self.guest("env", "OMARCHY_PATH=" + self.source, self.source + "/bin/omarchy-shell", "everest.app-switcher", action)

  def state(self):
    return json.loads(self.ipc("state"))

  def events(self, events):
    if not events:
      return
    payload = [{"type": "key", "data": {"down": down, "key": {"type": "qcode", "data": code}}} for code, down in events]
    with keyboard.controller.Qmp(self.vm.qmp_path) as qmp:
      qmp.execute("input-send-event", {"events": payload})
    for code, down in events:
      if down:
        self.held.add(code)
      else:
        self.held.discard(code)

  def tap(self, code):
    self.events([(code, True), (code, False)])

  def chord(self, reverse=False, both=False):
    self.events([("meta_l", True)] + ([("meta_r", True)] if both else []))
    if reverse:
      self.events([("shift", True)])
    self.tap("tab")
    if reverse:
      self.events([("shift", False)])
    if not self.wait(lambda: self.state()["open"], timeout=6):
      raise RuntimeError("Super+Tab did not open the application switcher")
    return self.state()

  def release(self):
    self.events([(code, False) for code in sorted(self.held)])

  def close(self):
    self.ipc("cancel")
    self.release()
    if not self.wait(lambda: not self.state()["open"]):
      raise RuntimeError("switcher cancellation did not settle")

  def client(self, address):
    return next((client for client in self.query("clients") if client["address"] == address), None)

  def owned(self):
    return [client for client in self.query("clients") if client["address"] in self.addresses]

  def group_for(self, address):
    return next((app for app in self.state()["apps"] if address.lower() in [item.lower() for item in app["windows"]]), None)

  def layers(self, namespace):
    return [layer for monitor in self.query("layers").values() for level in monitor.get("levels", {}).values()
            for layer in level if layer.get("namespace") == namespace]

  def hide_test_overlays(self):
    if self.test_menu_opened:
      self.guest(self.source + "/bin/omarchy-shell", "shell", "hide", "omarchy.menu")
      self.test_menu_opened = False
      if not self.wait(lambda: not self.layers("omarchy-menu")):
        raise RuntimeError("owned menu did not close")
    if self.test_apps_opened:
      if self.layers("omarchy-dock-apps"):
        self.guest(self.source + "/bin/omarchy-shell", "omarchy.dock", "apps")
      self.test_apps_opened = False
      if not self.wait(lambda: not self.layers("omarchy-dock-apps")):
        raise RuntimeError("owned Apps grid did not close")

  def focus_ready(self, address):
    self.focus(address)
    if not self.wait(lambda: self.query("activewindow").get("address") == address):
      raise RuntimeError("test-window focus did not settle")
    if not self.wait(lambda: bool(self.state()["apps"]) and address in self.state()["apps"][0]["windows"]):
      raise RuntimeError("switcher focus history did not catch up")

  def launch_terminal(self, suffix, app_id):
    before = {client["address"] for client in self.query("clients")}
    title = self.identity + " " + suffix
    command = shlex.join(["foot", "--app-id=" + app_id, "--title=" + title, "/bin/sleep", "600"])
    self.dispatch("hl.dsp.exec_cmd(" + json.dumps(command) + ")")
    created = None

    def appeared():
      nonlocal created
      created = next((client for client in self.query("clients") if client["address"] not in before and client.get("title") == title), None)
      return created is not None

    if not self.wait(appeared, timeout=10):
      raise RuntimeError("owned test terminal did not open: " + suffix)
    self.addresses.add(created["address"])
    return created["address"]

  def launch_files(self):
    self.directory = self.guest("mktemp", "-d", "/tmp/" + self.identity + ".XXXXXX")
    before = {client["address"] for client in self.query("clients")}
    self.dispatch("hl.dsp.exec_cmd(" + json.dumps(shlex.join(["nautilus", "--new-window", self.directory])) + ")")
    created = None

    def appeared():
      nonlocal created
      created = next((client for client in self.query("clients") if client["address"] not in before
                      and client.get("class") == "org.gnome.Nautilus"), None)
      return created is not None

    if not self.wait(appeared, timeout=10):
      raise RuntimeError("owned Files window did not open")
    self.addresses.add(created["address"])
    return created["address"]

  def guard(self):
    self.vm.load()
    self.vm.require_running()
    if self.guest("systemd-detect-virt") not in ("kvm", "qemu"):
      raise RuntimeError("application switching checks require the isolated QEMU/KVM guest")
    self.evaluate("assert(_G.omarchy_macos_desktop == true and os.getenv('OMARCHY_PATH') == "
                  + json.dumps(self.source) + ", 'exact macOS source profile is inactive')")
    if self.guest("hyprctl", "configerrors") or self.state()["open"]:
      raise RuntimeError("guest must start with valid configuration and a closed app switcher")
    if {self.WORKSPACE, self.OTHER_WORKSPACE} & {workspace["id"] for workspace in self.query("workspaces")}:
      raise RuntimeError("private application-switcher workspaces 95/96 are already in use")
    self.original_clients = {client["address"]: client for client in self.query("clients")}
    self.original_active = self.query("activewindow").get("address")
    self.original_cursor = self.query("cursorpos")
    self.original_workspace = self.query("activeworkspace")["id"]
    self.original_config_hashes = self.config_hashes()
    if self.query("submap") != "default":
      raise RuntimeError("switcher tests require the ordinary compositor keymap")
    if self.layers("omarchy-menu") or self.layers("omarchy-dock-apps"):
      raise RuntimeError("switcher tests require Menu and Apps to start closed")
    if any(client.get("class") == "foot" for client in self.original_clients.values()):
      raise RuntimeError("shortcut shielding check must not risk pre-existing foot windows")
    if self.original_workspace < 1:
      raise RuntimeError("guest must start on an ordinary workspace")
    self.allowed = True

  def config_hashes(self):
    return self.guest("bash", "-c", 'sha256sum "${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua" "${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json"')

  def expect_commit(self, address):
    closed = self.wait(lambda: not self.state()["open"])
    focused = self.wait(lambda: self.query("activewindow").get("address") == address)
    return closed and focused

  def prepare_pair(self, first, second):
    self.close()
    self.focus_ready(second)
    self.focus_ready(first)

  def select(self, key):
    for _ in range(len(self.state()["order"]) + 1):
      before = self.state()["selectedKey"]
      if before == key:
        return
      self.tap("tab")
      if not self.wait(lambda: self.state()["selectedKey"] != before):
        raise RuntimeError("switcher selection did not advance")
    raise RuntimeError("application is missing from the open switcher: " + key)

  def exercise(self):
    self.guard()
    self.focus_workspace(self.WORKSPACE)
    first = self.launch_terminal("Terminal A", "foot")
    second = self.launch_terminal("Terminal B", "foot")
    minimized = self.launch_terminal("Minimized app", self.identity + "-minimized")
    auxiliary = self.launch_terminal("Next live app", self.identity + "-auxiliary")
    self.focus_workspace(self.OTHER_WORKSPACE)
    files = self.launch_files()
    if not self.wait(lambda: all(self.group_for(address) for address in self.addresses)):
      raise RuntimeError("test applications did not appear in the switcher model")

    foot_group = self.group_for(first)["key"]
    files_group = self.group_for(files)["key"]
    minimized_group = self.group_for(minimized)["key"]
    groups = [app for app in self.state()["apps"] if first in app["windows"] or second in app["windows"]]
    self.check("two real foot windows share one application identity", len(groups) == 1 and first in groups[0]["windows"] and second in groups[0]["windows"], groups=groups)
    self.check("Files has a distinct application identity", files_group != foot_group, files=files_group, terminal=foot_group)

    self.focus_ready(first)
    self.prepare_pair(second, files)
    opened = self.chord()
    self.check("Super+Tab selects the previous application", opened["selectedKey"] == files_group,
               expected=files_group, actual=opened, screenshot=self.capture("01-grouped-applications"))
    self.check("held switcher chord owns its compositor keymap", self.query("submap") == "everest-app-switcher")
    index = opened["order"].index(opened["selectedKey"])
    expected = opened["order"][(index + 1) % len(opened["order"])]
    self.tap("tab")
    repeated = self.wait(lambda: self.state()["selectedKey"] == expected)
    self.check("repeated Tab advances one app group", repeated, expected=expected, actual=self.state())
    self.events([("shift", True)])
    self.tap("tab")
    self.events([("shift", False)])
    self.check("Shift+Tab reverses within the same chord", self.wait(lambda: self.state()["selectedKey"] == files_group), actual=self.state())
    self.release()
    self.check("Super release commits MRU window across workspaces", self.expect_commit(files)
               and self.query("activeworkspace")["id"] == self.OTHER_WORKSPACE, active=self.query("activewindow").get("address"))

    self.prepare_pair(second, files)
    self.events([("meta_l", True), ("tab", True), ("tab", False), ("meta_l", False)])
    self.check("quick Super release commits before overlay mapping", self.expect_commit(files),
               active=self.query("activewindow").get("address"), state=self.state())

    self.prepare_pair(second, files)
    self.events([("meta_l", True), ("tab", True)])
    time.sleep(0.08)
    self.events([("meta_l", False)])
    released = time.monotonic()
    committed_while_tab_held = self.wait(lambda: not self.state()["open"]
                                       and self.query("activewindow").get("address") == files, timeout=0.75)
    release_seconds = time.monotonic() - released
    state_while_tab_held = self.state()
    keymap_while_tab_held = self.query("submap")
    self.events([("tab", False)])
    self.check("releasing Super commits promptly while Tab remains held", committed_while_tab_held
               and keymap_while_tab_held == "default", observed_seconds=release_seconds,
               state_while_tab_held=state_while_tab_held, active=self.query("activewindow").get("address"))

    self.prepare_pair(second, files)
    self.chord()
    self.tap("q")
    time.sleep(0.1)
    self.check("unrelated Command shortcut cannot quit underlying windows during a chord",
               self.state()["open"] and self.client(first) is not None and self.client(second) is not None)
    self.tap("esc")
    self.release()

    self.prepare_pair(second, files)
    self.chord()
    self.tap("esc")
    self.release()
    cancelled = self.wait(lambda: not self.state()["open"])
    self.check("Escape cancels and preserves original focus", cancelled
               and self.wait(lambda: self.query("activewindow").get("address") == second), active=self.query("activewindow").get("address"))

    self.prepare_pair(second, files)
    self.test_menu_opened = True
    self.events([("meta_l", True)])
    self.tap("esc")
    self.release()
    self.check("ordinary Super+Escape still opens the System menu outside a chord",
               self.wait(lambda: bool(self.layers("omarchy-menu"))) and not self.state()["open"])
    self.chord()
    self.tap("esc")
    self.release()
    self.check("cancelling the switcher preserves its underlying menu",
               self.wait(lambda: not self.state()["open"]) and bool(self.layers("omarchy-menu")))
    self.hide_test_overlays()

    self.prepare_pair(second, files)
    self.test_menu_opened = True
    self.guest(self.source + "/bin/omarchy-shell", "shell", "summon", "omarchy.menu", "{}")
    if not self.wait(lambda: bool(self.layers("omarchy-menu"))):
      raise RuntimeError("owned underlying menu did not open")
    self.chord()
    self.release()
    self.check("commit dismisses an underlying exclusive menu and focuses its app",
               self.expect_commit(files) and self.wait(lambda: not self.layers("omarchy-menu")))
    self.hide_test_overlays()

    self.prepare_pair(second, files)
    self.test_apps_opened = True
    self.guest(self.source + "/bin/omarchy-shell", "omarchy.dock", "apps")
    if not self.wait(lambda: bool(self.layers("omarchy-dock-apps"))):
      raise RuntimeError("owned underlying Apps grid did not open")
    self.chord()
    self.release()
    self.check("commit dismisses the Apps grid and focuses its app",
               self.expect_commit(files) and self.wait(lambda: not self.layers("omarchy-dock-apps")))
    self.hide_test_overlays()

    self.prepare_pair(files, second)
    self.dispatch('hl.dsp.window.move({ workspace = "special:' + self.special_workspace
                  + '", window = "address:' + auxiliary + '", follow = false })')
    self.dispatch('hl.dsp.workspace.toggle_special(' + json.dumps(self.special_workspace) + ')')
    self.focus(auxiliary)
    if not self.wait(lambda: self.query("activewindow").get("address") == auxiliary):
      raise RuntimeError("owned special-workspace window did not focus")
    opened = self.chord()
    self.check("switching from an excluded special workspace selects the most recent eligible app",
               opened["selectedKey"] == files_group, state=opened)
    self.release()
    self.check("excluded special-workspace selection commits the correct app", self.expect_commit(files))
    if any(monitor.get("specialWorkspace", {}).get("name") == "special:" + self.special_workspace for monitor in self.query("monitors")):
      self.dispatch('hl.dsp.workspace.toggle_special(' + json.dumps(self.special_workspace) + ')')
    self.dispatch('hl.dsp.window.move({ workspace = "' + str(self.WORKSPACE)
                  + '", window = "address:' + auxiliary + '", follow = false })')

    self.prepare_pair(second, files)
    opened = self.chord(both=True)
    self.events([("meta_l", False)])
    time.sleep(0.15)
    self.check("releasing one of two held Super keys keeps the chord open", self.state()["open"], state=self.state())
    self.events([("meta_r", False)])
    self.check("releasing the last Super key commits", self.expect_commit(files), selection=opened["selectedKey"])

    self.close()
    self.focus_ready(minimized)
    self.focus_ready(second)
    self.guest("env", "PATH=" + self.source + "/bin:/usr/local/bin:/usr/bin", self.source + "/bin/omarchy-hyprland-window-minimize", minimized)
    if not self.wait(lambda: self.client(minimized)["workspace"]["name"] == "special:minimized"):
      raise RuntimeError("native minimize fixture did not park the owned window")
    self.check("minimized application remains in the switcher", self.wait(lambda: bool(self.group_for(minimized))
               and minimized in self.group_for(minimized)["minimized"]), key=minimized_group)
    self.chord()
    self.select(minimized_group)
    self.release()
    restored = self.expect_commit(minimized)
    self.check("committing a minimized app restores and focuses its window", restored
               and self.client(minimized)["workspace"]["id"] == self.WORKSPACE,
               window=self.client(minimized), screenshot=self.capture("02-minimized-app-restored"))

    # Put an owned app immediately after the app that will close. This keeps
    # the closure/commit check away from pre-existing applications.
    self.close()
    for address in (auxiliary, minimized, files, second):
      self.focus_ready(address)
    self.chord()
    self.select(minimized_group)
    closing = self.state()
    remaining = [key for key in closing["order"] if key != minimized_group]
    expected_key = remaining[min(closing["order"].index(minimized_group), len(remaining) - 1)]
    expected_target = next(app["targetAddress"] for app in closing["apps"] if app["key"] == expected_key)
    if expected_target not in self.addresses:
      raise RuntimeError("closing-app fixture would activate a pre-existing window")
    self.dispatch('hl.dsp.window.close({ window = "address:' + minimized + '" })')
    removed = self.wait(lambda: self.group_for(minimized) is None)
    self.check("closing the selected app selects the next live identity", removed
               and self.wait(lambda: self.state()["selectedKey"] == expected_key), state=self.state())
    self.release()
    self.check("commit after closure targets a live application", self.expect_commit(expected_target), active=self.query("activewindow").get("address"))

  def cleanup(self):
    if not self.allowed:
      return
    self.close()
    self.hide_test_overlays()
    self.check("ordinary compositor keymap restored", self.query("submap") == "default")
    if self.query("submap") == "everest-app-switcher":
      self.dispatch('hl.dsp.submap("reset")')
    if any(monitor.get("specialWorkspace", {}).get("name") == "special:" + self.special_workspace for monitor in self.query("monitors")):
      self.dispatch('hl.dsp.workspace.toggle_special(' + json.dumps(self.special_workspace) + ')')
    self.focus_workspace(self.original_workspace)
    for client in self.owned():
      self.dispatch('hl.dsp.window.close({ window = "address:' + client["address"] + '" })')
    self.check("owned test windows closed", self.wait(lambda: not self.owned()))
    remaining = {client["address"]: client for client in self.query("clients")}
    if self.original_active in remaining:
      self.focus(self.original_active)
    self.dispatch("hl.dsp.cursor.move({ x = " + str(self.original_cursor["x"]) + ", y = " + str(self.original_cursor["y"]) + " })")
    self.check("existing window state preserved", all(address in remaining and all(before[key] == remaining[address][key]
               for key in ("at", "size", "workspace", "fullscreen", "floating", "pinned")) for address, before in self.original_clients.items()))
    self.check("original workspace restored", self.query("activeworkspace")["id"] == self.original_workspace)
    self.check("configuration files preserved", self.config_hashes() == self.original_config_hashes)
    self.check("configuration remains valid", self.guest("hyprctl", "configerrors") == "")
    if self.directory:
      self.guest("rmdir", self.directory)


if __name__ == "__main__":
  arguments = argparse.ArgumentParser(description=__doc__)
  arguments.add_argument("--state", required=True, help="existing isolated VM controller state directory")
  arguments.add_argument("--guest-source", default="/home/omarchy/src/everest-desktop", help="exact active source checkout in the VM")
  arguments.add_argument("--artifacts", help="host directory for screenshots; defaults to a unique directory in VM state")
  options = arguments.parse_args()
  sys.exit(AppSwitcherSmoke(options.state, options.guest_source, options.artifacts).execute())
