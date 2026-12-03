"""The look lab: the same Everest surfaces, shot the same way, so every look change is judged alike.

  dev/macos/look-capture live OUT
      On the running Everest session: announce it with a notification, open each
      surface briefly, take a read-only grim shot into OUT and put the desktop
      back. Run it from the session whose desktop it should capture.
  dev/macos/look-capture nested OUT [--run DIR] [--scale N] [--mode WxH@HZ] [--only NAME]... [--theme NAME] [--wallpaper FILE]
      The same surfaces in a hidden nested preview, once over the wallpaper alone
      and once with a bright white browser window behind them, then one contact
      sheet per surface in OUT/sheets.
  dev/macos/look-capture compare BEFORE AFTER OUT
      Contact sheets of two nested captures: before on the left, after on the
      right, the wallpaper above and the bright window below.
"""

import argparse
import contextlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
FORK = HERE.parents[1]
NOTICE = "Look review: taking screenshots"
BACKDROPS = ("wallpaper", "window")
# Surfaces that only mean something with windows open.
NEEDS_WINDOWS = ("app-switcher", "window-menu")
LIVE_SURFACES = ("control-center", "notification-center", "menu", "mission-control", "apps-grid")
NESTED_SURFACES = ("desktop", "banner", "control-center", "notification-center", "menu", "mission-control", "apps-grid",
                   "audio-panel", "app-switcher", "window-menu")

# A browser-like page: nearly all white, with the small grey and black text that
# glass in front of it has to stay readable over.
BROWSER_QML = """import QtQuick
import QtQuick.Window

Window {
  visible: true
  title: "Look lab browser"
  color: "#ffffff"
  width: 1840
  height: 960

  Rectangle {
    id: toolbar
    width: parent.width
    height: 52
    color: "#f2f2f4"
    Row {
      x: 16
      anchors.verticalCenter: parent.verticalCenter
      spacing: 10
      Repeater {
        model: 4
        Rectangle { width: 30; height: 30; radius: 15; color: "#e3e3e7" }
      }
      Rectangle {
        width: toolbar.width - 220
        height: 30
        radius: 15
        color: "#ffffff"
        Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "everest.example/alpine/field-notes"; color: "#1d1d1f"; font.pixelSize: 13 }
      }
    }
  }

  Column {
    x: 80
    anchors.top: toolbar.bottom
    anchors.topMargin: 36
    spacing: 18
    Text { text: "Field notes from the north face"; color: "#111113"; font.pixelSize: 34; font.weight: Font.DemiBold }
    Repeater {
      model: 5
      Column {
        spacing: 12
        Row {
          spacing: 24
          Rectangle { width: 220; height: 96; radius: 10; color: ["#ff8f70", "#6cb6ff", "#5fd18b", "#f5c06b", "#c49bff"][index] }
          Column {
            spacing: 6
            Repeater {
              model: 4
              Text {
                text: "The light came over the ridge at six and the whole valley turned pale. Snow, rock and sky ran together; every line of the map was legible."
                color: "#3a3a3e"
                font.pixelSize: 14
              }
            }
          }
        }
        Rectangle { width: 1400; height: 1; color: "#e5e5ea" }
      }
    }
  }
}
"""


def run(command, env=None, check=False, capture=True):
  return subprocess.run([str(part) for part in command], env=env, check=check, capture_output=capture, text=True)


class Desktop:
  """One Everest desktop to capture: the live session, or the nested preview."""

  def __init__(self, env, hyprctl, output=None):
    self.env = env
    self.hyprctl = hyprctl
    self.output = output

  def shell(self, *arguments):
    return run(["omarchy-shell", *arguments], env=self.env)

  def hypr(self, *arguments):
    return run([self.hyprctl, *arguments], env=self.env)

  def json(self, query):
    return json.loads(self.hypr("-j", query).stdout)

  def shot(self, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    command = ["grim"] + (["-o", self.output] if self.output else []) + [path]
    run(command, env=self.env, check=True)
    print(f"[{time.strftime('%T')}] {path}")

  def notify(self, headline, body, timeout=9000):
    run(["omarchy-notification-send", "--app-name", "Look lab", "-t", timeout, headline, body], env=self.env, check=True)

  def dismiss(self, headline):
    self.shell("notifications", "dismiss", headline)

  def overview(self):
    self.hypr("eval", 'hl.plugin.hymission.toggle("onlycurrentworkspace")')

  def switch_workspace(self, workspace):
    self.hypr("dispatch", f'hl.dsp.focus({{ workspace = "{workspace}" }})')
    time.sleep(1.4)

  def window_menu_payload(self):
    """The active window's green button, as the titlebars plugin would report it."""
    window = self.json("activewindow")
    if not window.get("address"):
      return None
    monitor = next((m for m in self.json("monitors") if m["id"] == window.get("monitor")), None)
    if not monitor:
      return None
    return json.dumps({"address": window["address"], "monitor": monitor["name"],
                       "x": window["at"][0] - monitor["x"] + 52, "y": window["at"][1] - monitor["y"] - 24, "w": 14, "h": 14})

  @contextlib.contextmanager
  def surface(self, name):
    """Open one surface, and close it again however the capture goes."""
    if name == "desktop":
      yield
      return
    if name == "banner":
      self.notify("Snow report", "18 cm of fresh powder above 2,400 m. Lifts open at 08:30.")
      time.sleep(1.6)
      try:
        yield
      finally:
        self.dismiss("Snow report")
        time.sleep(0.8)
      return
    openings = {
      "control-center": (lambda: self.shell("everest.control-center", "open"), lambda: self.shell("everest.control-center", "close")),
      "notification-center": (lambda: self.shell("everest.notification-center", "open"),
                              lambda: self.shell("everest.notification-center", "close")),
      "menu": (lambda: self.shell("shell", "toggle", "omarchy.menu", '{"menu":"root"}'), lambda: self.shell("shell", "hide", "omarchy.menu")),
      "mission-control": (self.overview, self.overview),
      "apps-grid": (lambda: self.shell("omarchy.dock", "apps"), lambda: self.shell("omarchy.dock", "apps")),
      "audio-panel": (lambda: self.shell("omarchy.audio", "open"), lambda: self.shell("omarchy.audio", "close")),
      "app-switcher": (lambda: self.shell("everest.app-switcher", "next"), lambda: self.shell("everest.app-switcher", "cancel")),
      "window-menu": (lambda: self.shell("everest.window-menu", "open", self.window_menu_payload() or "{}"),
                      lambda: self.shell("everest.window-menu", "close")),
    }
    opening, closing = openings[name]
    opening()
    time.sleep(1.6)
    try:
      yield
    finally:
      closing()
      time.sleep(0.8)

  def capture(self, name, path):
    with self.surface(name):
      self.shot(path)


def live(args):
  out = Path(args.out).resolve()
  env = os.environ.copy()
  private = Path("/opt/everest-session/bin/hyprctl")
  hyprctl = env.get("HYPRCTL") or (str(private) if private.exists() else "hyprctl")
  desktop = Desktop(env, hyprctl)
  start = desktop.json("activeworkspace")["id"]
  taken = {workspace["id"] for workspace in desktop.json("workspaces") if workspace.get("windows", 0) > 0}
  empty = next((number for number in range(1, 11) if number not in taken), None)

  desktop.shell("notifications", "ping")
  desktop.notify(NOTICE, "For about 30 seconds overlays open and close by themselves. Please don't type meanwhile.")
  try:
    time.sleep(2.5)
    desktop.shot(out / "notification-banner.png")
    time.sleep(5)
  finally:
    desktop.dismiss(NOTICE)
  time.sleep(0.8)

  # Over whatever the user has open, then over the wallpaper on an empty Space.
  for name in LIVE_SURFACES:
    if name != "apps-grid":
      desktop.capture(name, out / f"{name}-over-window.png")
  if empty is None:
    print("Every Space holds a window; skipping the wallpaper shots.", file=sys.stderr)
    return
  try:
    desktop.switch_workspace(empty)
    desktop.capture("desktop", out / "desktop-dock.png")
    for name in ("control-center", "notification-center", "menu", "apps-grid"):
      desktop.capture(name, out / f"{name}-over-wallpaper.png")
  finally:
    desktop.switch_workspace(start)


def nested_preview(arguments, run_dir, check=True, capture=False):
  return subprocess.run([sys.executable, str(HERE / "nested_preview.py"), "--run", str(run_dir), *arguments],
                        check=check, capture_output=capture, text=True)


def wait_for_window(desktop, field, value):
  for _ in range(60):
    if any(client.get(field) == value for client in desktop.json("clients")):
      time.sleep(1.2)
      return
    time.sleep(0.2)
  raise SystemExit(f"The {value} window did not open in the preview.")


def open_in(desktop, command, rule):
  quoted = "env GTK_USE_PORTAL=0 GDK_DEBUG=no-portals " + " ".join(command)
  desktop.hypr("dispatch", f"hl.dsp.exec_cmd({json.dumps(quoted)}, {rule})")


def nested(args):
  out = Path(args.out).resolve()
  run_dir = Path(args.run).resolve()
  surfaces = args.only or NESTED_SURFACES
  start = ["start", "--hidden", "--private-bus", "--scale", args.scale, "--mode", args.mode]
  if args.packages:
    start += ["--packages", args.packages]
  nested_preview(start, run_dir)
  try:
    state = json.loads((run_dir / "state.json").read_text())
    env = os.environ.copy()
    for name in ("HYPRLAND_INSTANCE_SIGNATURE", "DISPLAY", "LD_LIBRARY_PATH", "DBUS_SESSION_BUS_ADDRESS", "QT_QPA_PLATFORMTHEME"):
      env.pop(name, None)
    env.update(state["env"])
    desktop = Desktop(env, str(run_dir / "prefix/session/bin/hyprctl"), output="HEADLESS-1")
    time.sleep(4)
    if args.theme:
      # The theme picks the compositor's glass set too, as it reloads.
      run(["omarchy-theme-set", args.theme], env={**env, "OMARCHY_THEME_OFFLINE": "1"}, check=True)
      desktop.hypr("reload")
      time.sleep(4)
    if args.wallpaper:
      desktop.shell("background", "setInstant", str(Path(args.wallpaper).resolve()))
      time.sleep(2)
    # A few notifications for the banner deck and Notification Center to show.
    for headline, body in (("Calendar", "Summit briefing at 15:00 in the hut."), ("Messages", "Ana: the north route is clear, bring the long rope.")):
      desktop.notify(headline, body, timeout=1000)
    time.sleep(1.5)
    desktop.shell("notifications", "dismissAll")
    time.sleep(0.8)
    # Panels and menus build on their first open; do that off camera.
    for name in ("control-center", "notification-center", "menu", "audio-panel"):
      if name in surfaces:
        with desktop.surface(name):
          pass

    for backdrop in BACKDROPS:
      if backdrop == "window":
        # Sized to the output's logical size, clear of the menu bar and the Dock.
        monitor = desktop.json("monitors")[0]
        width, height = (round(monitor[side] / monitor["scale"]) for side in ("width", "height"))
        page = run_dir / "browser.qml"
        page.write_text(BROWSER_QML.replace("width: 1840", f"width: {width - 80}").replace("height: 960", f"height: {height - 170}"))
        open_in(desktop, ["foot", "--app-id", "look-lab-terminal"], '{ float = true, size = "760 460", move = "60 90" }')
        wait_for_window(desktop, "class", "look-lab-terminal")
        open_in(desktop, ["/usr/lib/qt6/bin/qml", str(page)], f'{{ float = true, size = "{width - 60} {height - 170}", move = "30 72" }}')
        wait_for_window(desktop, "title", "Look lab browser")
      for name in surfaces:
        if name in NEEDS_WINDOWS and backdrop != "window":
          continue
        desktop.capture(name, out / backdrop / f"{name}.png")
  finally:
    nested_preview(["stop"], run_dir, check=False)
  sheets(out, out / "sheets")


def label(path, text):
  return ["(", str(path), "-set", "label", text, ")"]


def montage(images, columns, destination):
  destination.parent.mkdir(parents=True, exist_ok=True)
  command = ["magick", "montage", "-depth", "8", "-font", "Adwaita-Sans", "-pointsize", "22", "-background", "#202024", "-fill", "#ffffff"]
  for path, text in images:
    command += label(path, text)
  command += ["-tile", f"{columns}x", "-geometry", "960x540+8+8", f"PNG24:{destination}"]
  run(command, check=True)


def sheets(captures, destination):
  names = sorted({path.name for backdrop in BACKDROPS for path in (captures / backdrop).glob("*.png")})
  for name in names:
    images = [(captures / backdrop / name, backdrop) for backdrop in BACKDROPS if (captures / backdrop / name).is_file()]
    montage(images, len(images), destination / name)
    print(destination / name)


def compare(args):
  before, after, out = (Path(value).resolve() for value in (args.before, args.after, args.out))
  names = sorted({path.name for backdrop in BACKDROPS for path in (after / backdrop).glob("*.png")})
  with tempfile.TemporaryDirectory() as temporary:
    missing = Path(temporary) / "missing.png"
    run(["magick", "-size", "1920x1080", "xc:#000000", missing], check=True)
    for name in names:
      images = []
      for backdrop in BACKDROPS:
        if not (after / backdrop / name).is_file():
          continue
        for side, root in (("before", before), ("after", after)):
          path = root / backdrop / name
          images.append((path if path.is_file() else missing, f"{side}, over the {backdrop}"))
      montage(images, 2, out / name)
      print(out / name)


def main():
  parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
  commands = parser.add_subparsers(dest="action", required=True)
  living = commands.add_parser("live")
  living.add_argument("out")
  living.set_defaults(handler=live)
  nesting = commands.add_parser("nested")
  nesting.add_argument("out")
  nesting.add_argument("--run", default=str(FORK.parent / "native/nested-look"))
  nesting.add_argument("--packages")
  nesting.add_argument("--mode", default="1920x1080@60")
  nesting.add_argument("--scale", default="1")
  nesting.add_argument("--theme", help="switch the preview to this theme first, e.g. everest")
  nesting.add_argument("--wallpaper", help="show this wallpaper instead of the theme's")
  nesting.add_argument("--only", action="append", choices=NESTED_SURFACES, help="capture only these surfaces")
  nesting.set_defaults(handler=nested)
  comparing = commands.add_parser("compare")
  comparing.add_argument("before")
  comparing.add_argument("after")
  comparing.add_argument("out")
  comparing.set_defaults(handler=compare)
  args = parser.parse_args()
  if shutil.which("magick") is None and args.action != "live":
    raise SystemExit("look-capture needs ImageMagick's magick.")
  try:
    args.handler(args)
  except subprocess.CalledProcessError as error:
    raise SystemExit(f"look-capture: {error}\n{error.stderr or ''}")


if __name__ == "__main__":
  main()
