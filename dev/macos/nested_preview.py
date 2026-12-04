"""Run the full Everest desktop on its own compositor build, nested in the current session.

The patched Hyprland, its plugins, the Everest toolkit and this checkout's shell
run inside a private nested compositor with a private home, runtime directory
and GSettings store, so nothing touches the daily desktop's configuration.

  dev/macos/nested-preview start [--hidden]   start it (in a window, or on a hidden output)
      [--mode WxH@HZ] [--scale N]             size of the hidden output (default 1920x1080@60 at 1x)
      [--private-bus]                         give it a session bus of its own, so its notifications stay inside
      [--theme NAME]                          start with another theme, selected without touching the host
  dev/macos/nested-preview shot FILE.png      screenshot the nested desktop
  dev/macos/nested-preview run COMMAND...     run a command inside it (hyprctl, omarchy-shell, apps)
  dev/macos/nested-preview open COMMAND...    launch an application in it, on a private D-Bus session
  dev/macos/nested-preview stop               stop it and remove its runtime directory

The host Hyprland keeps its own Super bindings, so in a window most Command
chords reach the host; use --hidden with `run` for scripted checks.
"""

import argparse
import json
import os
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import stage_laptop_preview as stage  # noqa: E402

FORK = HERE.parents[1]
MARKER = ".everest-nested"
# Commands the nested desktop must never run against the daily session's
# processes or user manager: they would act on the host desktop.
HOST_ACTIONS = ("pkill", "killall", "systemctl", "loginctl", "uwsm", "omarchy-restart-shell",
                "omarchy-restart-walker", "omarchy-update-available", "omarchy-hyprland-monitor-watch",
                "dbus-update-activation-environment", "systemd-run")
# uwsm-app would start the app in a scope of the daily session's user manager.
# Here it starts the app inside the nested session instead, on a private D-Bus
# session and without portals, so launchers and terminals opened by bindings
# appear in the preview and cannot reach the daily desktop's bus.
UWSM_APP = """#!/bin/bash
# The nested preview has no user manager of its own.
while (( $# )); do
  case $1 in
    --) shift; break ;;
    -s | -t | -a | -u | -d | -S | -p) shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
exec env GTK_USE_PORTAL=0 GDK_DEBUG=no-portals dbus-run-session -- "$@"
"""

NESTED_POWERPROFILES = """#!/bin/bash
# A stand-in that keeps the nested desktop's power profile to itself.
state="${0%/*}/power-profile"
current=$(cat "$state" 2>/dev/null || echo balanced)
case $1 in
get) echo "$current" ;;
set) echo "$2" >"$state" ;;
list)
  for profile in performance balanced power-saver; do
    if [[ $profile == "$current" ]]; then mark="*"; else mark=" "; fi
    printf '%s %s:\n\n' "$mark" "$profile"
  done
  ;;
esac
"""

NESTED_CONFIG = """-- Nested Everest preview: the daily desktop's user manager and D-Bus
-- activation environment stay untouched, so nothing here calls uwsm,
-- systemctl or dbus-update-activation-environment.
hl.env("LD_LIBRARY_PATH", "")
omarchy_macos_desktop = true
omarchy_default_gestures = false
omarchy_macos_nested = true
dofile(os.getenv("OMARCHY_PATH") .. "/default/hypr/bootstrap.lua")
package.preload["default.hypr.autostart"] = function() end

require("default.hypr.omarchy")
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
require("default.hypr.toggles")
require("default.hypr.macos-plugins")
require("default.hypr.macos")
require("default.hypr.macos-shell")
require("default.hypr.macos-materials")
hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true } })
-- The hidden output stands in for a 1080p laptop panel at 1x unless asked otherwise.
hl.monitor({ output = "HEADLESS-1", mode = os.getenv("EVEREST_NESTED_MODE") or "1920x1080@60", position = "0x0",
  scale = tonumber(os.getenv("EVEREST_NESTED_SCALE")) or 1 })
-- default.hypr.envs moves the checkout's bin/ to the front of PATH, ahead of
-- the host-action stubs. Put them back first, once, however often this reloads.
local stubs = os.getenv("EVEREST_NESTED_STUBS")
local path = { stubs }
for entry in os.getenv("PATH"):gmatch("[^:]+") do
  if entry ~= stubs then table.insert(path, entry) end
end
hl.env("PATH", table.concat(path, ":"))
"""


def default_run():
  return FORK.parent / "native/nested"


def load_state(run):
  path = run / "state.json"
  if not path.is_file():
    raise SystemExit("No nested Everest preview is running. Start one with: dev/macos/nested-preview start")
  return json.loads(path.read_text())


def nested_env(state):
  environment = os.environ.copy()
  for name in ("HYPRLAND_INSTANCE_SIGNATURE", "DISPLAY", "LD_LIBRARY_PATH", "DBUS_SESSION_BUS_ADDRESS", "QT_QPA_PLATFORMTHEME"):
    environment.pop(name, None)
  environment.update(state["env"])
  return environment


def host_hyprctl(*arguments):
  return subprocess.run(["hyprctl", *arguments], capture_output=True, text=True, check=False)


def prepare(run, packages_dir):
  if run.exists():
    if not (run / MARKER).is_file():
      raise SystemExit(f"{run} exists and is not a nested preview directory; refusing to replace it")
    shutil.rmtree(run)
  run.mkdir(parents=True)
  (run / MARKER).write_text("nested Everest preview; safe to delete\n")
  prefix = run / "prefix"
  prefix.mkdir()

  packages = stage.select_packages(packages_dir, stage.recipe_pins(FORK))
  for package in packages.values():
    stage.extract_package(package["path"], prefix)
  # The Mission Control search helper links the private hyprutils too.
  helper = prefix / "usr/lib/omarchy-hymission/hymission-search-input"
  helper.rename(helper.with_name("hymission-search-input.native"))
  helper.write_text(stage.native_wrapper(prefix, "usr/lib/omarchy-hymission/hymission-search-input.native", guard=False))
  helper.chmod(0o755)
  (prefix / "source").mkdir()
  (prefix / "source/omarchy").symlink_to(FORK)

  values = {"PREFIX": str(prefix), "USER": "everest-nested", "DAILY_UID": os.getuid(), "MATERIALS": "true"}
  stage.seed_profile(run, FORK, str(prefix), values, True)
  stage.install_applications(prefix / "usr/share", FORK)
  home = run / "profile/home"
  (home / ".config/hypr/hyprland.lua").write_text(NESTED_CONFIG)
  # Shader work: Hyprland reads ~/.config/hypr/shaders/<file> before its built-in
  # copy, so a changed shader can be tried here without rebuilding the package.
  shaders = os.environ.get("EVEREST_PREVIEW_SHADERS")
  if shaders:
    target = home / ".config/hypr/shaders"
    target.mkdir(parents=True, exist_ok=True)
    for shader in Path(shaders).glob("*.frag"):
      shutil.copyfile(shader, target / shader.name)
  # An installed user has Omarchy's foot entry, whose X-TerminalArg keys let a
  # launcher give a terminal its own app id, which window rules match.
  applications = home / ".local/share/applications"
  applications.mkdir(parents=True, exist_ok=True)
  shutil.copyfile(FORK / "applications/foot.desktop", applications / "foot.desktop")

  stubs = run / "host-actions"
  stubs.mkdir()
  for name in HOST_ACTIONS:
    stub = stubs / name
    # omarchy-update-available exits 0 to say an update is waiting: say none is.
    status = 1 if name == "omarchy-update-available" else 0
    stub.write_text(f"#!/bin/bash\n# The nested preview never acts on the host session.\nexit {status}\n")
    stub.chmod(0o755)
  (stubs / "uwsm-app").write_text(UWSM_APP)
  (stubs / "uwsm-app").chmod(0o755)
  # The session bus is the host's, whose gvfs would empty the daily trash.
  gio = stubs / "gio"
  gio.write_text('#!/bin/bash\n# Emptying the trash reaches only the nested home.\n'
                 'if [[ $1 == "trash" && " $* " == *" --empty "* ]]; then\n'
                 '  exec find "${XDG_DATA_HOME:?}/Trash/files" "${XDG_DATA_HOME:?}/Trash/info" -mindepth 1 -delete\n'
                 'else\n  exec /usr/bin/gio "$@"\nfi\n')
  gio.chmod(0o755)
  # Power profiles belong to the host too: the nested desktop gets its own.
  profiles = stubs / "powerprofilesctl"
  profiles.write_text(NESTED_POWERPROFILES)
  profiles.chmod(0o755)
  return prefix, home, stubs


def start(args):
  if os.geteuid() == 0:
    raise SystemExit("Run as your own user.")
  outer_runtime = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
  outer_wayland = os.environ.get("WAYLAND_DISPLAY", "")
  outer_wayland = outer_wayland if outer_wayland.startswith("/") else str(outer_runtime / outer_wayland)
  if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") or not Path(outer_wayland).is_socket():
    raise SystemExit("Start this from a running Hyprland session.")
  run = Path(args.run).resolve()
  if (run / "state.json").is_file():
    stop(args)
  prefix, home, stubs = prepare(run, Path(args.packages).resolve())

  # A short runtime path keeps hypr/<signature>/.socket2.sock under sun_path.
  runtime = Path(tempfile.mkdtemp(prefix="evn.", dir="/tmp"))
  for name in (("pipewire-0", "pulse") if args.private_bus else ("bus", "pipewire-0", "pulse")):
    if (outer_runtime / name).exists():
      (runtime / name).symlink_to(outer_runtime / name)
  environment = {
    "XDG_RUNTIME_DIR": str(runtime),
    "HOME": str(home),
    "XDG_CONFIG_HOME": str(home / ".config"),
    "XDG_STATE_HOME": str(home / ".local/state"),
    "XDG_DATA_HOME": str(home / ".local/share"),
    "XDG_CACHE_HOME": str(home / ".cache"),
    "XDG_DATA_DIRS": f"{prefix}/usr/share:/usr/local/share:/usr/share",
    "OMARCHY_PATH": str(FORK),
    "OMARCHY_MACOS_PREFIX": str(prefix),
    # An Everest session points this at its own live layout, which the preview
    # would otherwise read and its commands write.
    "OMARCHY_SHELL_CONFIG": str(home / ".config/omarchy/shell.json"),
    "OMARCHY_STARTUP_BACKGROUND": "",
    "EVEREST_NESTED_STUBS": str(stubs),
    "PATH": f"{stubs}:{prefix}/session/bin:{FORK}/bin:/usr/local/bin:/usr/bin",
    "GSETTINGS_BACKEND": "keyfile",
    "OMARCHY_UI_FONT": "Inter Variable, Adwaita Sans",
    "OMARCHY_MENU_FONT": "Inter Variable, Adwaita Sans",
    "HYPRLAND_NO_RT": "1",
    "HYPRLAND_NO_SD_NOTIFY": "1",
    "HYPRLAND_NO_SD_VARS": "1",
    "HYPRLAND_NO_CRASHREPORTER": "1",
    "EVEREST_NESTED_MODE": args.mode,
    "EVEREST_NESTED_SCALE": args.scale,
  }
  # Glass research switches (EVEREST_GLASS_LIQUID, EVEREST_GLASS_TIMING) reach the nested compositor.
  environment.update({name: value for name, value in os.environ.items() if name.startswith("EVEREST_GLASS_")})
  if args.private_bus:
    start_bus(runtime, environment)
  (prefix / "session/bin").mkdir(parents=True, exist_ok=True)
  # The seeded shell startup files read this, as in the dedicated preview account.
  (prefix / "session/environment").write_text(
    "# Nested Everest preview environment, sourced by the seeded shell startup files.\n"
    + "".join(f"export {name}={shlex.quote(value)}\n" for name, value in environment.items() if not name.startswith("HYPRLAND_")))
  hyprctl = prefix / "session/bin/hyprctl"
  hyprctl.write_text(stage.native_wrapper(prefix, "usr/bin/hyprctl", guard=False))
  hyprctl.chmod(0o755)

  if args.theme:
    # Headless: only the private home changes. A live switch would also run the
    # hooks that reach the machine (boot splash colours, keyboard lighting).
    choosing = {**os.environ, **environment, "OMARCHY_THEME_HEADLESS": "1"}
    for name in ("HYPRLAND_INSTANCE_SIGNATURE", "DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
      choosing.pop(name, None)
    subprocess.run([str(FORK / "bin/omarchy-theme-set"), args.theme], env=choosing, capture_output=True, check=True)

  launcher = runtime / "run-hyprland"
  exports = "".join(f"export {name}={shlex.quote(value)}\n" for name, value in environment.items())
  launcher.write_text(
    "#!/bin/bash\n"
    "unset HYPRLAND_INSTANCE_SIGNATURE DISPLAY DBUS_SESSION_BUS_ADDRESS\n"
    + exports
    + f"export WAYLAND_DISPLAY={shlex.quote(outer_wayland)}\n"
    + f"export LD_LIBRARY_PATH={shlex.quote(str(prefix / 'usr/lib'))}\n"
    + "ulimit -c 0\n"
    # A caller that runs at low priority (nice) keeps the preview there too: the
    # host compositor launches it, so the niceness is not inherited.
    + f"echo $$ >{shlex.quote(str(runtime / 'hyprland.pid'))}\n"
    + f"exec nice -n {os.nice(0)} {shlex.quote(str(prefix / 'usr/bin/Hyprland'))} --config {shlex.quote(str(home / '.config/hypr/hyprland.lua'))}"
    + f" >{shlex.quote(str(run / 'hyprland.log'))} 2>&1\n")
  launcher.chmod(0o755)

  rule = '{ workspace = "special:everest-nested silent", float = true, no_initial_focus = true, size = "1920 1080" }' if args.hidden \
    else '{ float = true, center = true, size = "1600 1000" }'
  result = host_hyprctl("dispatch", f"hl.dsp.exec_cmd({json.dumps(str(launcher))}, {rule})")
  if result.returncode != 0:
    raise SystemExit("The host compositor refused to launch the nested desktop: " + result.stdout + result.stderr)

  signature = wayland = ""
  for _ in range(200):
    hypr = runtime / "hypr"
    signature = next((entry.name for entry in hypr.iterdir()), "") if hypr.is_dir() else ""
    wayland = next((entry.name for entry in runtime.iterdir() if entry.name.startswith("wayland-") and not entry.name.endswith(".lock")), "")
    if signature and wayland:
      probe = subprocess.run([str(hyprctl), "-j", "monitors"], env={**os.environ, "XDG_RUNTIME_DIR": str(runtime), "HYPRLAND_INSTANCE_SIGNATURE": signature},
                             capture_output=True, text=True, check=False)
      if probe.returncode == 0:
        break
    time.sleep(0.05)
  else:
    log = (run / "hyprland.log").read_text(errors="replace")[-3000:] if (run / "hyprland.log").exists() else ""
    raise SystemExit("The nested compositor did not become ready.\n" + log)

  environment.update({"HYPRLAND_INSTANCE_SIGNATURE": signature, "WAYLAND_DISPLAY": wayland})
  state = {"run": str(run), "runtime": str(runtime), "pid": int((runtime / "hyprland.pid").read_text()), "hidden": args.hidden, "env": environment}
  (run / "state.json").write_text(json.dumps(state, indent=2) + "\n")
  env = nested_env(state)

  # Nested on purpose: no start-hyprland supervisor, so drop its warning.
  subprocess.run(["hyprctl", "dismissnotify"], env=env, capture_output=True, check=False)
  if args.hidden:
    subprocess.run(["hyprctl", "output", "create", "headless", "HEADLESS-1"], env=env, capture_output=True, check=True)
    monitors = json.loads(subprocess.run(["hyprctl", "-j", "monitors"], env=env, capture_output=True, text=True, check=True).stdout)
    for monitor in monitors:
      if monitor["name"].startswith("WAYLAND-"):
        subprocess.run(["hyprctl", "output", "remove", monitor["name"]], env=env, capture_output=True, check=False)

  # GTK reads the private keyfile store (GSETTINGS_BACKEND=keyfile), which the
  # theme's GNOME step fills: Everest GTK, icons, font and left traffic lights.
  # It only runs with a session bus; the keyfile backend itself needs none.
  subprocess.run(["omarchy-theme-set-gnome"], env={**env, "DBUS_SESSION_BUS_ADDRESS": "disabled:"}, capture_output=True, check=False)

  # Through the compositor, as the session's own autostart does, so the shell
  # inherits what the profile sets with hl.env (the material geometry API).
  shell = (f"QS_NO_RELOAD_POPUP=1 QS_DISABLE_CRASH_HANDLER=1 quickshell -p {shlex.quote(str(FORK / 'shell'))} --no-color"
           f" >{shlex.quote(str(run / 'shell.log'))} 2>&1")
  subprocess.run(["hyprctl", "dispatch", f"hl.dsp.exec_cmd({json.dumps(shell)})"], env=env, capture_output=True, check=True)
  for _ in range(150):
    plugins = subprocess.run(["omarchy-shell", "shell", "listPlugins"], env=env, capture_output=True, text=True, check=False)
    if plugins.returncode == 0 and plugins.stdout.strip().startswith("["):
      break
    time.sleep(0.2)
  else:
    print("The shell did not answer yet; see", run / "shell.log", file=sys.stderr)
  print(json.dumps({"running": True, "hidden": args.hidden, "run": str(run), "hyprland_log": str(run / "hyprland.log"),
                    "shell_log": str(run / "shell.log")}, indent=2))


def start_bus(runtime, environment):
  """A session bus at the nested runtime's own socket. It carries that runtime
  directory in its environment, so stopping the preview ends it too."""
  socket = runtime / "bus"
  subprocess.Popen(["dbus-daemon", "--session", f"--address=unix:path={socket}", "--nofork", "--nopidfile"],
                   env={**environment, "XDG_RUNTIME_DIR": str(runtime)}, stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
  for _ in range(100):
    if socket.is_socket():
      return
    time.sleep(0.05)
  raise SystemExit("The nested preview's session bus did not start.")


def nested_processes(runtime, compositor):
  """Processes started inside the nested session, which share its runtime directory."""
  marker = f"XDG_RUNTIME_DIR={runtime}".encode()
  found = []
  for process in Path("/proc").iterdir():
    if not process.name.isdigit() or int(process.name) == compositor:
      continue
    try:
      if marker in (process / "environ").read_bytes().split(b"\0"):
        found.append(int(process.name))
    except OSError:
      pass
  return found


def wait_gone(pids, attempts=60):
  for _ in range(attempts):
    alive = []
    for pid in pids:
      try:
        os.kill(pid, 0)
        alive.append(pid)
      except ProcessLookupError:
        pass
    if not alive:
      return []
    pids = alive
    time.sleep(0.05)
  return pids


def stop(args):
  run = Path(args.run).resolve()
  path = run / "state.json"
  if not path.is_file():
    return
  state = json.loads(path.read_text())
  runtime = Path(state["runtime"])
  # Clients first, the compositor last. A portal helper or app that loses its
  # compositor first segfaults, and every crash reaches the daily desktop as a
  # crash notification.
  clients = nested_processes(runtime, state["pid"])
  for pid in clients:
    try:
      os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
      pass
  for pid in wait_gone(clients):
    try:
      os.kill(pid, signal.SIGKILL)
    except ProcessLookupError:
      pass
  try:
    os.killpg(state["pid"], signal.SIGTERM)
  except (ProcessLookupError, PermissionError):
    try:
      os.kill(state["pid"], signal.SIGTERM)
    except ProcessLookupError:
      pass
  wait_gone([state["pid"]])
  # Anything the compositor started while it was going down.
  for pid in nested_processes(runtime, state["pid"]):
    try:
      os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
      pass
  if runtime.name.startswith("evn.") and runtime.parent == Path("/tmp"):
    shutil.rmtree(runtime, ignore_errors=True)
  path.unlink()


def shot(args):
  state = load_state(Path(args.run).resolve())
  command = ["grim"] + (["-o", "HEADLESS-1"] if state["hidden"] else []) + [args.file]
  sys.exit(subprocess.run(command, env=nested_env(state)).returncode)


def run_command(args):
  state = load_state(Path(args.run).resolve())
  sys.exit(subprocess.run(args.command, env=nested_env(state)).returncode)


def open_app(args):
  state = load_state(Path(args.run).resolve())
  # A private bus keeps single-instance applications from handing the window
  # to an instance already running on the daily desktop.
  # GTK_USE_PORTAL=0 and GDK_DEBUG=no-portals keep GTK from activating a
  # second portal stack on that private bus.
  command = "env GTK_USE_PORTAL=0 GDK_DEBUG=no-portals dbus-run-session -- " + shlex.join(args.command)
  sys.exit(subprocess.run(["hyprctl", "dispatch", f"hl.dsp.exec_cmd({json.dumps(command)})"], env=nested_env(state)).returncode)


def main():
  parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
  parser.add_argument("--run", default=str(default_run()), help="nested preview directory (default: ../native/nested beside this checkout)")
  commands = parser.add_subparsers(dest="action", required=True)
  starting = commands.add_parser("start")
  starting.add_argument("--hidden", action="store_true", help="render on a hidden 1920x1080 output instead of a window")
  starting.add_argument("--mode", default="1920x1080@60", help="hidden output mode")
  starting.add_argument("--scale", default="1", help="hidden output scale")
  starting.add_argument("--theme", help="start with this theme instead of everest-dark")
  starting.add_argument("--private-bus", action="store_true", help="run on a session bus of its own")
  starting.add_argument("--packages", default=str(FORK.parent / "native/packages"), help="dev/macos/build-native output directory")
  starting.set_defaults(handler=start)
  commands.add_parser("stop").set_defaults(handler=stop)
  shooting = commands.add_parser("shot")
  shooting.add_argument("file")
  shooting.set_defaults(handler=shot)
  running = commands.add_parser("run")
  running.add_argument("command", nargs=argparse.REMAINDER)
  running.set_defaults(handler=run_command)
  opening = commands.add_parser("open")
  opening.add_argument("command", nargs=argparse.REMAINDER)
  opening.set_defaults(handler=open_app)
  args = parser.parse_args()
  try:
    args.handler(args)
  except (RuntimeError, subprocess.CalledProcessError) as error:
    raise SystemExit(f"nested-preview: {error}")


if __name__ == "__main__":
  main()
