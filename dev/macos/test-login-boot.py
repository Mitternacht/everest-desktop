#!/usr/bin/python3
"""Exercise the Everest splash, login screen and session without installing,
rebooting or signing in."""

import ctypes
import importlib.util
import json
import os
from pathlib import Path
import pwd
import re
import resource
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SOURCES = HERE / "login-boot"
spec = importlib.util.spec_from_file_location("login_boot", HERE / "install_login_boot.py")
install = importlib.util.module_from_spec(spec)
spec.loader.exec_module(install)

PLYMOUTH_SCRIPT = "/usr/lib/plymouth/script.so"
QML = "/usr/lib/qt6/bin/qml"
PREPARE_ENV = "/usr/lib/uwsm/prepare-env.sh"


def session_values(root, **overrides):
  account = pwd.getpwuid(os.getuid())
  return {"PREFIX": str(root / "native"), "SESSION": str(root / "session"), "USER": account.pw_name,
          "UID": os.getuid(), "MATERIALS": "false", **overrides}


# A stand-in for the parts of Plymouth the theme draws with, written in
# Plymouth's own language so the real parser and interpreter run the theme.
PLYMOUTH_HOST = """
global.missing = 0;
fun make_image(w, h) {
  image = [];
  image.w = w;
  image.h = h;
  image.GetWidth = fun() { return this.w; };
  image.GetHeight = fun() { return this.h; };
  image.Scale = fun(w, h) { return make_image(w, h); };
  return image;
}
fun load_image(name) {
%IMAGES%
  global.missing++;
  return make_image(1, 1);
}
# Callable and holding members at once, as Plymouth composes its own Image.
Image.Text = fun(text, r, g, b) { return make_image(100, 20); };
Image = load_image | Image;
fun Sprite(image) {
  sprite = [];
  sprite.image = image;
  sprite.opacity = 1;
  sprite.SetImage = fun(image) { this.image = image; };
  sprite.SetPosition = fun(x, y, z) { this.x = x; this.y = y; };
  sprite.SetOpacity = fun(o) { this.opacity = o; };
  sprite.SetZ = fun(z) {};
  return sprite;
}
Window.GetWidth = fun() { return global.window_width; };
Window.GetHeight = fun() { return global.window_height; };
Window.SetBackgroundTopColor = fun(r, g, b) {};
Window.SetBackgroundBottomColor = fun(r, g, b) {};
Plymouth.GetMode = fun() { return "%MODE%"; };
Plymouth.SetRefreshFunction = fun(f) { global.on_refresh = f; };
Plymouth.SetBootProgressFunction = fun(f) { global.on_progress = f; };
Plymouth.SetSystemUpdateFunction = fun(f) { global.on_update = f; };
Plymouth.SetQuitFunction = fun(f) { global.on_quit = f; };
Plymouth.SetDisplayNormalFunction = fun(f) { global.on_normal = f; };
Plymouth.SetDisplayPasswordFunction = fun(f) { global.on_password = f; };
Plymouth.SetDisplayMessageFunction = fun(f) { global.on_message = f; };
Plymouth.SetHideMessageFunction = fun(f) { global.on_hide_message = f; };
global.window_width = 2560;
global.window_height = 1600;
"""

PLYMOUTH_DRIVER = """
fun visible_bullets() {
  count = 0;
  for (index = 0; index < global.max_bullets; index++) {
    if (bullet.sprites[index] && bullet.sprites[index].opacity == 1) count++;
  }
  return count;
}
global.start_track = track.sprite.opacity;
global.covers = (wallpaper.sprite.image.w >= 2560) && (wallpaper.sprite.image.h >= 1600) && (wallpaper.sprite.x <= 0) && (wallpaper.sprite.y <= 0);
for (frame = 0; frame < 100; frame++) global.on_refresh();
global.early_fill = fill.sprite.image.w;

global.on_password("Unlock", 40);
for (frame = 0; frame < 100; frame++) global.on_refresh();
global.asking_track = track.sprite.opacity;
global.asking_entry = entry.sprite.opacity;
global.many_bullets = visible_bullets();
global.on_password("Unlock", 3);
global.few_bullets = visible_bullets();
global.on_normal();
global.after_entry = entry.sprite.opacity;
global.after_bullets = visible_bullets();
global.after_track = track.sprite.opacity;

global.on_progress(1.0, 0.1);
global.on_progress(2.0, 0.8);
global.real_fill = fill.sprite.image.w;
global.real_share = fill.sprite.image.w / track.width;
global.on_progress(3.0, 0.2);
global.late_fill = fill.sprite.image.w;
global.window_width = 1280;
global.window_height = 800;
global.on_refresh();
global.resized_share = fill.sprite.image.w / track.width;
global.on_quit();
global.final_share = fill.sprite.image.w / track.width;
global.final_track = track.sprite.opacity;
"""


@unittest.skipUnless(Path(PLYMOUTH_SCRIPT).is_file() and shutil.which("rsvg-convert") and shutil.which("magick"),
                     "needs Plymouth's script plugin and the staging image tools")
class PlymouthTheme(unittest.TestCase):
  @classmethod
  def setUpClass(cls):
    # The interpreter runs in this process; a fault in it needs no core dump.
    resource.setrlimit(resource.RLIMIT_CORE, (0, resource.getrlimit(resource.RLIMIT_CORE)[1]))
    cls.temporary = tempfile.TemporaryDirectory()
    root = Path(cls.temporary.name)
    install.stage_plymouth(HERE.parents[1], root)
    cls.theme = root / install.PLYMOUTH.lstrip("/")
    cls.library = ctypes.CDLL(PLYMOUTH_SCRIPT)
    cls.library.script_parse_string.restype = ctypes.c_void_p
    cls.library.script_parse_string.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
    cls.library.script_state_new.restype = ctypes.c_void_p
    cls.library.script_state_new.argtypes = [ctypes.c_void_p]
    cls.library.script_lib_math_setup.argtypes = [ctypes.c_void_p]
    cls.library.script_obj_hash_get_number.restype = ctypes.c_double
    cls.library.script_obj_hash_get_number.argtypes = [ctypes.c_void_p, ctypes.c_char_p]

    class Result(ctypes.Structure):
      _fields_ = [("type", ctypes.c_int), ("object", ctypes.c_void_p)]

    cls.library.script_execute.restype = Result
    cls.library.script_execute.argtypes = [ctypes.c_void_p, ctypes.c_void_p]

  @classmethod
  def tearDownClass(cls):
    cls.temporary.cleanup()

  def execute(self, mode, driver):
    images = []
    for path in sorted(self.theme.glob("*.png")):
      width, height = struct.unpack(">II", path.read_bytes()[16:24])
      images.append(f'  if (name == "{path.name}") return make_image({width}, {height});')
    host = PLYMOUTH_HOST.replace("%IMAGES%", "\n".join(images)).replace("%MODE%", mode)
    program = host + (self.theme / "everest.script").read_text() + driver
    operation = self.library.script_parse_string(program.encode(), b"everest-test")
    self.assertTrue(operation, "Plymouth's parser rejected the theme")
    state = self.library.script_state_new(None)
    self.library.script_lib_math_setup(state)
    self.library.script_execute(state, operation)
    table = ctypes.cast(state, ctypes.POINTER(ctypes.c_void_p))[1]
    return lambda name: self.library.script_obj_hash_get_number(table, name.encode())

  def test_plymouth_parses_the_shipped_script_as_it_is(self):
    self.assertTrue(self.library.script_parse_string((self.theme / "everest.script").read_bytes(), b"everest.script"))

  def test_boot_with_disk_passphrase(self):
    value = self.execute("boot", PLYMOUTH_DRIVER)
    self.assertEqual(value("missing"), 0, "the script asks for an image staging does not render")
    self.assertEqual(value("covers"), 1)
    self.assertEqual(value("start_track"), 1)
    self.assertGreater(value("early_fill"), 1)
    self.assertEqual((value("asking_track"), value("asking_entry")), (0, 1))
    self.assertEqual((value("many_bullets"), value("few_bullets")), (24, 3))
    self.assertEqual((value("after_entry"), value("after_bullets"), value("after_track")), (0, 0, 1))
    self.assertAlmostEqual(value("real_share"), 0.8, delta=0.02)
    self.assertGreaterEqual(value("late_fill"), value("real_fill"), "the bar must never move backwards")
    self.assertAlmostEqual(value("resized_share"), 0.8, delta=0.02)
    self.assertEqual((value("final_share"), value("final_track")), (1, 1))

  def test_shutdown_shows_no_progress_bar(self):
    value = self.execute("shutdown", """
for (frame = 0; frame < 100; frame++) global.on_refresh();
global.on_progress(1.0, 0.1);
global.on_progress(2.0, 0.9);
global.on_quit();
global.track_opacity = track.sprite.opacity;
global.mark_opacity = mark.sprite.opacity;
""")
    self.assertEqual((value("track_opacity"), value("mark_opacity")), (0, 1))


class Session(unittest.TestCase):
  def setUp(self):
    self.temporary = tempfile.TemporaryDirectory()
    self.root = Path(self.temporary.name)
    self.addCleanup(self.temporary.cleanup)

  def guard(self, **overrides):
    values = session_values(self.root, **overrides)
    install.stage_session(HERE.parents[1], self.root / "stage", values)
    for name in ("PREFIX", "SESSION"):
      Path(values[name]).mkdir(exist_ok=True)
    staged = self.root / "stage" / values["SESSION"].lstrip("/") / "guard"
    return subprocess.run(["/bin/bash", "-c", 'set -euo pipefail; source "$1"; echo accepted', "guard", staged],
                          capture_output=True, text=True)

  def test_guard_refuses_another_account(self):
    result = self.guard(UID=os.getuid() + 1)
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("account only", result.stderr)

  def test_guard_refuses_trees_the_user_can_rewrite(self):
    result = self.guard()
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("root-owned", result.stderr)
    self.assertNotIn("accepted", result.stdout)

  @unittest.skipUnless(Path(PREPARE_ENV).is_file() and Path("/usr/share/uwsm/env.d/10-omarchy").is_file(),
                       "needs uwsm and the packaged Omarchy environment loader")
  def test_session_environment_wins_over_the_packaged_bootstrap(self):
    values = session_values(self.root)
    install.stage_session(HERE.parents[1], self.root / "stage", values)
    session = self.root / "stage" / values["SESSION"].lstrip("/")
    for path in (session / "xdg/uwsm/env.d").iterdir():
      path.write_text(path.read_text().replace(values["SESSION"], str(session)))
    for name in ("home", "runtime"):
      (self.root / name).mkdir()
    variables = self.root / "variables"
    variables.write_text("__SELF_NAME__=uwsm\n__WM_ID__=start-hyprland\n__WM_ID_UNIT_STRING__=start-hyprland\n"
                         "__WM_BIN_ID__=start_hyprland\n__WM_DESKTOP_NAMES__=Hyprland\n__WM_FIRST_DESKTOP_NAME__=Hyprland\n"
                         "__WM_DESKTOP_NAMES_EXCLUSIVE__=true\n__LOAD_PROFILE__=false\n__OIFS__=\" \t\n\"\n"
                         "__RANDOM_MARK__=everestmark\nIN_UWSM_ENV_PRELOADER=true\n")
    environment = {"HOME": str(self.root / "home"), "XDG_RUNTIME_DIR": str(self.root / "runtime"),
                   "PATH": "/usr/local/bin:/usr/bin", "XDG_CONFIG_DIRS": f"{session / 'xdg'}:/etc/xdg",
                   "XDG_DATA_DIRS": "/usr/local/share:/usr/share"}
    result = subprocess.run(["/bin/sh", PREPARE_ENV, variables], env=environment, capture_output=True, text=True, timeout=60)
    self.assertEqual(result.returncode, 0, result.stderr)
    loaded = dict(item.split("=", 1) for item in result.stdout.split("everestmark", 1)[1].split("\0") if "=" in item)
    self.assertEqual(loaded["OMARCHY_PATH"], values["PREFIX"] + "/source/omarchy")
    self.assertEqual(loaded["PATH"].split(":")[:2], [values["SESSION"] + "/bin", values["PREFIX"] + "/source/omarchy/bin"])
    self.assertEqual(loaded["XDG_DATA_DIRS"].split(":")[0], values["PREFIX"] + "/usr/share")


def machine(login="sddm", splash="plymouth"):
  return install.Machine(login, splash)


def plan(machine, rebuild="sudo omarchy-boot-rebuild", avatar=None, face_existed=False):
  blocks, skipped = install.command_blocks(Path("/home/x/stage dir"), "/opt/everest-session", "alex", avatar, face_existed,
                                           "omarchy", rebuild, machine)
  steps, revert = [], []
  for title, _, commands in blocks:
    if title == "Revert":
      revert = commands
    elif title[0].isdigit():
      steps += commands
  return steps, revert, dict(skipped), [command for _, _, commands in blocks for command in commands]


class Installer(unittest.TestCase):
  def assert_reverted(self, steps, revert):
    added = []
    for command in steps:
      words = install.shlex.split(command)
      if words[:2] == ["sudo", "install"]:
        added += words[-1:] if "-Dm644" in words else words[words.index("0755") + 1:]
    removed = [word for command in revert if install.shlex.split(command)[1] in ("rm", "mv")
               for word in install.shlex.split(command)]
    self.assertEqual([path for path in added if path not in removed], [])

  def test_revert_restores_choices_before_removing_every_added_path(self):
    for avatar, face_existed in ((None, False), (Path("/a"), False), (Path("/a"), True)):
      steps, revert, _, _ = plan(machine(), avatar=avatar, face_existed=face_existed)
      self.assert_reverted(steps, revert)
      face = "/usr/share/sddm/faces/alex.face.icon"
      if face_existed:
        self.assertIn(f"sudo mv {face}.before-everest {face}", revert)
        self.assertNotIn(f"sudo rm -f {face}", revert)
      switched = revert.index("sudo plymouth-set-default-theme omarchy")
      deleted = next(index for index, command in enumerate(revert) if command.startswith("sudo rm -rf"))
      self.assertLess(switched, revert.index("sudo omarchy-boot-rebuild"))
      self.assertLess(revert.index("sudo omarchy-boot-rebuild"), deleted)

  def test_migrated_machine_gets_one_install_command_and_its_undo(self):
    steps, revert, _, every = plan(machine("greetd", "omarchy-splash"))
    self.assertNotRegex("\n".join(every), r"sddm|plymouth|boot-rebuild")
    self.assertEqual(install.shlex.split(steps[0])[1:], ["--from", "/home/x/stage dir"])
    self.assertTrue(Path(install.shlex.split(steps[0])[0]).is_file())
    self.assertEqual((len(steps), revert), (1, ["sudo /opt/everest-session/manage remove"]))

  def test_without_omarchy_boot_rebuild_nothing_rebuilds_a_boot_image(self):
    _, _, skipped, every = plan(machine(), rebuild=None)
    self.assertNotRegex("\n".join(every), r"mkinitcpio|boot-rebuild|plymouth-set-default-theme")
    self.assertIn("omarchy-boot-rebuild is not installed", skipped["Boot splash"])

  def test_detects_the_login_screen_and_boot_splash_of_a_system(self):
    with tempfile.TemporaryDirectory() as temporary:
      system = Path(temporary)
      for folder in ("etc/systemd/system", "etc/mkinitcpio.conf.d"):
        (system / folder).mkdir(parents=True)
      link = system / "etc/systemd/system/display-manager.service"
      link.symlink_to("/usr/lib/systemd/system/sddm.service")
      (system / "etc/mkinitcpio.conf.d/00-hooks.conf").write_text("HOOKS=(base udev plymouth encrypt)\n")
      self.assertEqual(install.detect_machine(system), ("sddm", "plymouth"))
      link.unlink()
      link.symlink_to("/usr/lib/systemd/system/greetd.service")
      (system / "etc/mkinitcpio.conf.d/10-splash.conf").write_text("HOOKS=(base udev omarchy-splash encrypt)\n")
      self.assertEqual(install.detect_machine(system), ("greetd", "omarchy-splash"))

  def test_restaging_over_an_installed_everest_still_reverts_to_omarchy(self):
    with tempfile.TemporaryDirectory() as temporary:
      configuration = Path(temporary) / "plymouthd.conf"
      configuration.write_text("[Daemon]\nTheme=bgrt\n")
      self.assertEqual(install.current_plymouth_theme(configuration), "bgrt")
      configuration.write_text("[Daemon]\nTheme=everest\n")
      self.assertEqual(install.current_plymouth_theme(configuration), "omarchy")

  def test_bundle_without_the_desktop_modules_is_refused(self):
    with tempfile.TemporaryDirectory() as temporary:
      bundle = Path(temporary)
      (bundle / "session").mkdir()
      (bundle / "session/manifest.json").write_text("{}")
      with self.assertRaisesRegex(RuntimeError, "macos-shell.lua"):
        install.check_bundle(bundle)


GREETD = """# Written by omarchy-system-login.
[terminal]
vt = 1

[default_session]
command = "/usr/share/omarchy/default/splash/greeter alex"
user = "greeter"

[initial_session]
command = "/usr/share/omarchy/default/splash/login-session"
user = "alex"
"""


class Greetd(unittest.TestCase):
  """The one system file Everest changes, and the root tool that changes it."""

  def setUp(self):
    temporary = tempfile.TemporaryDirectory()
    self.addCleanup(temporary.cleanup)
    self.root = Path(temporary.name)
    self.system = self.root / "system"
    self.config = self.system / "etc/greetd/config.toml"
    self.config.parent.mkdir(parents=True)
    self.config.write_text(GREETD)

  def test_both_commands_reach_omarchy_when_everest_is_gone(self):
    changed = install.everest_greetd(GREETD, str(self.root / "session"), "alex")
    configuration = install.tomllib.loads(changed)
    for table, name, stock in (("default_session", "greeter", f"{install.GREETER} alex"), ("initial_session", "login", install.LOGIN_SESSION)):
      command = configuration[table]["command"].replace(stock, "echo stock")
      run = lambda: subprocess.run(["sh", "-c", "exec " + command], capture_output=True, text=True, check=True).stdout.strip()
      self.assertEqual(run(), "stock")
      install.write(self.root / "session" / name, "#!/bin/sh\necho everest $*\n", executable=True)
      self.assertEqual(run(), "everest alex" if name == "greeter" else "everest")

  def test_a_login_that_is_not_omarchys_for_this_user_is_refused(self):
    for old, new in (("greeter alex", "greeter sam"), ('login-session"\nuser = "alex"', 'login-session"\nuser = "sam"'),
                     (install.GREETER, "/usr/bin/tuigreet"), (install.LOGIN_SESSION, "sway")):
      with self.assertRaises(RuntimeError, msg=new):
        install.everest_greetd(GREETD.replace(old, new), "/opt/everest-session", "alex")
    without = GREETD.split("[initial_session]")[0]
    self.assertNotIn("initial_session", install.everest_greetd(without, "/opt/everest-session", "alex"))

  def staged(self, version):
    stage = self.root / f"stage-{version}"
    session = stage / "root/opt/everest-session"
    install.write(session / "login", f"#!/bin/sh\necho {version}\n", executable=True)
    install.write(stage / "root/opt/everest-macos/version", version)
    original = install.omarchy_greetd(self.system, "/opt/everest-session")
    install.write(stage / "greetd.omarchy.toml", original)
    install.write(stage / "greetd.toml", install.everest_greetd(original, "/opt/everest-session", "alex"))
    install.write(stage / "manage", install.render((SOURCES / "manage").read_text(),
                                                   {"PREFIX": "/opt/everest-macos", "SESSION": "/opt/everest-session", "USER": "nobody"}))
    return stage

  def manage(self, stage, *arguments):
    return subprocess.run(["bash", stage / "manage", *map(str, arguments)], env={**os.environ, "EVEREST_ROOT": str(self.system)},
                          capture_output=True, text=True)

  def installed(self):
    return (self.system / "opt/everest-macos/version").read_text()

  def test_install_update_rollback_and_remove(self):
    for version in ("one", "two"):
      stage = self.staged(version)
      self.assertEqual(self.manage(stage, "install", stage).returncode, 0)
      self.assertEqual(self.installed(), version)
    self.assertEqual(self.config.read_text(), install.everest_greetd(GREETD, "/opt/everest-session", "alex"))
    self.assertEqual(self.manage(stage, "rollback").returncode, 0)
    self.assertEqual(self.installed(), "one")
    self.assertEqual(self.manage(stage, "remove").returncode, 0)
    self.assertEqual(self.config.read_text(), GREETD)
    self.assertEqual(list((self.system / "opt").iterdir()), [])

  def test_install_changes_nothing_when_the_login_changed_since_staging(self):
    stage = self.staged("one")
    changed = GREETD.replace("vt = 1", "vt = 2")
    self.config.write_text(changed)
    result = self.manage(stage, "install", stage)
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("changed since Everest was staged", result.stderr)
    self.assertEqual(self.config.read_text(), changed)
    self.assertFalse((self.system / "opt").exists())


class Login(unittest.TestCase):
  """What greetd starts: Everest, or Omarchy whenever Everest does not come up."""

  def setUp(self):
    temporary = tempfile.TemporaryDirectory()
    self.addCleanup(temporary.cleanup)
    self.root = Path(temporary.name)
    self.state = self.root / "state/everest"
    self.log = self.root / "log"
    for name, body in (("omarchy", "echo omarchy >>$LOG"), ("uwsm", "exit 1"), ("systemd-cat", 'while [[ ${1:-} == --* ]]; do shift; done; (( $# > 0 )) || exec cat >/dev/null; exec "$@"')):
      install.write(self.root / "bin" / name, f"#!/bin/bash\n{body}\n", executable=True)
    text = (SOURCES / "session/login").read_text()
    for path, name in (("/usr/share/omarchy/default/splash/login-session", "omarchy"), ("/usr/bin/uwsm", "uwsm"),
                       ("/usr/share/omarchy/bin/omarchy-system-tiny", "tiny")):
      self.assertIn(path, text)
      text = text.replace(path, str(self.root / "bin" / name))
    install.write(self.root / "login", text.replace("@@SESSION@@", str(self.root)), executable=True)
    self.everest('rm -f "$XDG_STATE_HOME/everest/starting" "$XDG_STATE_HOME/everest/failures"')

  def everest(self, body, check="exit 0"):
    install.write(self.root / "start", f'#!/bin/bash\n[[ ${{1:-}} != "--check" ]] || {{ {check}; }}\necho everest >>$LOG\n{body}\n', executable=True)

  def login(self, *choice):
    self.log.write_text("")
    environment = {**os.environ, "HOME": str(self.root), "XDG_STATE_HOME": str(self.root / "state"), "LOG": str(self.log),
                   "PATH": f"{self.root / 'bin'}:{os.environ['PATH']}"}
    subprocess.run([self.root / "login", *choice], env=environment, check=True, timeout=30)
    return self.log.read_text().split()

  def test_a_good_start_stays_everest(self):
    self.assertEqual([self.login(), self.login()], [["everest"], ["everest"]])

  def test_omarchy_when_it_is_chosen(self):
    self.assertEqual(self.login("omarchy"), ["omarchy"])
    install.write(self.root / ".config/everest/session", "omarchy\n")
    self.assertEqual(self.login(), ["omarchy"])
    self.assertEqual(self.login("everest"), ["everest"])

  def test_an_armed_tiny_is_left_to_an_omarchy_that_has_it(self):
    install.write(self.root / "state/omarchy/tiny", "")
    self.assertEqual(self.login(), ["everest"])
    install.write(self.root / "bin/tiny", "", executable=True)
    self.assertEqual(self.login("everest"), ["omarchy"])

  def test_omarchy_when_a_library_is_missing(self):
    self.everest("", check="echo libfoo is gone; exit 1")
    self.assertEqual(self.login(), ["omarchy"])
    self.assertIn("libfoo is gone", (self.state / "fallback").read_text())

  def test_a_start_that_fails_twice_is_not_tried_again_unless_chosen(self):
    self.everest("exit 1")
    self.assertEqual([self.login(), self.login(), self.login()], [["everest", "omarchy"], ["everest", "omarchy"], ["omarchy"]])
    self.everest('rm -f "$XDG_STATE_HOME/everest/starting" "$XDG_STATE_HOME/everest/failures"')
    self.assertEqual([self.login("everest"), self.login()], [["everest"], ["everest"]])

  def test_omarchy_once_after_a_start_cut_off_by_the_power_button(self):
    install.write(self.state / "starting", "")
    self.assertEqual([self.login(), self.login()], [["omarchy"], ["everest"]])

  def test_omarchy_when_a_failed_start_could_not_be_noticed(self):
    # A full disk or a read-only home would otherwise switch the fallback off.
    self.state.mkdir(parents=True)
    (self.state / "starting").mkdir()
    (self.root / ".config/everest").mkdir(parents=True)
    self.assertEqual(self.login("everest"), ["omarchy"])

  def test_an_applied_source_steps_down_to_the_installed_everest(self):
    applied = self.root / ".local/share/everest/applied"
    # Everest comes up only without it, as when `everest apply` took a broken checkout.
    self.everest(f'[[ -e {applied} ]] || rm -f "$XDG_STATE_HOME/everest/starting"')
    install.write(applied, "/a/broken/source\n")
    self.assertEqual(self.login(), ["everest", "everest"])
    self.assertIn("installed Everest is running instead", (self.state / "fallback").read_text())
    self.assertEqual(self.login(), ["everest"])
    install.write(applied, "/a/broken/source\n")
    install.write(self.state / "starting", "")
    self.assertEqual(self.login(), ["everest"])
    self.assertFalse((self.state / "failures").exists())


class Terminal(unittest.TestCase):
  def test_environment_selects_everest_once_however_deep_shells_nest(self):
    with tempfile.TemporaryDirectory() as temporary:
      environment = Path(temporary) / "environment"
      environment.write_text(install.render((SOURCES / "session/environment").read_text(), {"PREFIX": "/opt/a", "SESSION": "/opt/b"}))
      # An outer shell can have run an older source, and the packaged bootstrap
      # runs before this file each time and puts itself first.
      install.write(Path(temporary) / ".local/share/everest/sources/2/shell/shell.qml", "")
      sources = Path(temporary) / ".local/share/everest/sources"
      install.write(sources.parent / "applied", f"{sources / '2'}\n")
      command = 'for turn in 1 2 3; do PATH="/usr/share/omarchy/bin:$PATH"; . "$1"; done; printf %s "$PATH"'
      result = subprocess.run(["sh", "-c", command, "sh", environment], env={"PATH": f"{sources / '1/bin'}:/opt/a/source/omarchy/bin:/usr/bin", "HOME": temporary}, capture_output=True, text=True, check=True)
    entries = result.stdout.split(":")
    self.assertEqual(entries, ["/opt/b/bin", str(sources / "2/bin"), "/usr/share/omarchy/bin", "/usr/share/omarchy/bin", "/usr/share/omarchy/bin", "/usr/bin"])

  def test_installer_adds_one_line_after_the_bootstrap_and_keeps_the_rest(self):
    with tempfile.TemporaryDirectory() as temporary:
      home, stage = Path(temporary) / "home", Path(temporary) / "stage"
      bashrc = "# mine\nsource /usr/share/omarchy/default/omarchy/env-bootstrap\nalias x=y\n"
      install.write(home / ".bashrc", bashrc)
      install.write(stage / "manage", "")
      (stage / "root/opt/everest-macos").mkdir(parents=True)
      install.write(Path(temporary) / "bin/sudo", "#!/bin/sh\n", executable=True)
      environment = {"HOME": str(home), "PATH": f"{temporary}/bin:/usr/bin"}
      for _ in range(2):
        subprocess.run([HERE / "install-everest", "--from", stage], env=environment, check=True, capture_output=True)
      lines = (home / ".bashrc").read_text().splitlines(keepends=True)
      added = [line for line in lines if "/opt/everest-session/environment" in line]
      self.assertEqual((len(added), lines.index(added[0])), (1, 3))
      self.assertEqual("".join(line for line in lines if line not in added and "Inside Everest" not in line), bashrc)
      self.assertEqual((home / ".bashrc.before-everest").read_text(), bashrc)


class Commands(unittest.TestCase):
  """Which Omarchy a command reaches from inside Everest."""

  def setUp(self):
    self.temporary = tempfile.TemporaryDirectory()
    self.addCleanup(self.temporary.cleanup)
    self.root = Path(self.temporary.name)
    install.stage_session(HERE.parents[1], self.root, {**session_values(self.root), "PREFIX": "/native", "SESSION": "/session"})
    # The wrappers name the installed Omarchy outright; here it is a stand-in.
    for wrapper in (self.root / "session/bin").iterdir():
      wrapper.write_text(wrapper.read_text().replace("/usr/share/omarchy", str(self.root / "system")))
    for tree in ("system", "tree"):
      for name in ("omarchy", "omarchy-update", "omarchy-refresh-pacman", "omarchy-refresh-shell", "omarchy-channel-current",
                   "omarchy-system-session", "omarchy-system-factory-reset", "omarchy-setup-security-passwordless-login"):
        install.write(self.root / tree / "bin" / name, f'#!/bin/bash\necho {tree} "${{0##*/}}" "$OMARCHY_PATH" "$@"\n', executable=True)
    install.write(self.root / "tree/bin/omarchy-voice", "#!/bin/bash\necho voice\n", executable=True)
    install.write(self.root / "tree/bin/omarchy-update-memory", "", executable=True)
    install.write(self.root / "tree/bin/omarchy-shell", '#!/bin/bash\necho shell "$OMARCHY_PATH" "$@"\n', executable=True)

  def run_command(self, *command):
    environment = {"HOME": str(self.root), "OMARCHY_PATH": str(self.root / "tree"),
                   "PATH": f"{self.root / 'session/bin'}:{self.root / 'tree/bin'}:/usr/bin"}
    result = subprocess.run(["bash", "-c", '"$@"', "bash", *command], env=environment, capture_output=True, text=True)
    return result.stdout.strip().replace(str(self.root) + "/", "")

  def test_what_manages_the_system_runs_from_the_installed_omarchy(self):
    for words in ("update", "up -y", "update available", "migrate", "channel current", "region global", "refresh pacman", "reinstall"):
      self.assertEqual(self.run_command("omarchy", *words.split()), f"system omarchy system {words}")
    # Everest's own copy would answer "dev" and so move the system to edge.
    self.assertEqual(self.run_command("omarchy-channel-current"), "system omarchy-channel-current system")
    self.assertEqual(self.run_command("omarchy-refresh-pacman", "stable"), "system omarchy-refresh-pacman system stable")
    self.assertEqual(self.run_command("omarchy", "security", "passwordless-login", "--active"),
                     "system omarchy-setup-security-passwordless-login system --active")
    self.assertEqual(self.run_command("omarchy", "system", "factory", "reset"), "system omarchy-system-factory-reset system")

  def test_the_desktop_runs_from_everest(self):
    self.assertEqual(self.run_command("omarchy", "refresh", "shell"), "tree omarchy tree refresh shell")
    self.assertEqual(self.run_command("omarchy", "bar", "set", "omarchy.clock", "format", "a  b"), "tree omarchy tree bar set omarchy.clock format a  b")
    self.assertEqual(self.run_command("omarchy", "system", "session", "status"), "tree omarchy-system-session tree status")
    # The installed one would take the word for an option and start an update.
    self.assertEqual(self.run_command("omarchy", "update", "memory"), "tree omarchy tree update memory")

  def test_what_needs_a_newer_omarchy_waits_for_it(self):
    self.assertEqual(self.run_command("omarchy", "voice", "status"), "")
    install.write(self.root / ".local/state/omarchy/tiny", "")
    self.run_command("omarchy", "system", "tiny", "off")
    self.assertFalse((self.root / ".local/state/omarchy/tiny").exists())
    install.write(self.root / "system/bin/omarchy-voice", "", executable=True)
    self.assertEqual(self.run_command("omarchy", "voice", "status"), "voice")


  def test_an_old_terminal_reaches_the_shell_that_runs_now(self):
    applied = self.root / ".local/share/everest/sources/2"
    install.write(applied / "bin/omarchy-shell", '#!/bin/bash\necho now "$@"\n', executable=True)
    install.write(applied / "shell/shell.qml", "")
    install.write(self.root / ".local/share/everest/applied", f"{applied}\n")
    (self.root / "session/bin/omarchy-shell").write_text(
      (self.root / "session/bin/omarchy-shell").read_text().replace("/session/environment", str(self.root / "session/environment")))
    old = self.root / ".local/share/everest/sources/1"
    self.assertEqual(self.run_command("env", f"OMARCHY_PATH={old}", "omarchy-shell", "lock", "lock"), "now lock lock")
    self.assertEqual(self.run_command("omarchy-shell", "shell", "ping"), "shell tree shell ping")


class Settings(unittest.TestCase):
  def test_an_unedited_layout_follows_the_source_and_an_edited_one_stays(self):
    with tempfile.TemporaryDirectory() as temporary:
      home, tree = Path(temporary) / "home", Path(temporary) / "tree"
      layout, config, old = tree / "dev/macos/profile-shell.json", home / ".config/everest/shell.json", Path(temporary) / "old.json"
      shipped = lambda size: json.dumps({"bar": {"layout": {"right": [], "tray": [{"id": "omarchy.elsewhen"}]}}, "dock": {"iconSize": size}})
      install.write(tree / "dev/macos/adopt-source", (HERE / "adopt-source").read_text(), executable=True)
      install.write(home / ".config/omarchy/shell.json", json.dumps({"bar": {"layout": {
        "center": [{"id": "omarchy.elsewhen", "cities": ["Oslo"]}, {"id": "omarchy.clock"}], "tray": [{"id": "some.plugin"}]}}}))

      def adopt(size):
        if layout.exists():
          shutil.copy(layout, old)
        install.write(layout, shipped(size))
        subprocess.run([tree / "dev/macos/adopt-source", *([old] if old.exists() else [])], env={"HOME": str(home), "PATH": "/usr/bin"}, check=True)
        return json.loads(config.read_text())

      first = adopt(48)
      self.assertEqual(first["bar"]["layout"]["tray"], [{"id": "omarchy.elsewhen", "cities": ["Oslo"]}, {"id": "some.plugin"}])
      self.assertEqual(adopt(50)["dock"]["iconSize"], 50)
      config.write_text(json.dumps({**json.loads(config.read_text()), "mine": True}))
      self.assertEqual((adopt(52)["dock"]["iconSize"], json.loads(config.read_text())["mine"]), (50, True))


class Undo(unittest.TestCase):
  def test_undo_goes_back_in_order_and_never_to_something_undone(self):
    with tempfile.TemporaryDirectory() as temporary:
      root = Path(temporary)
      installed, data, log = root / "installed", root / ".local/share/everest", root / "log"
      text = (HERE / "everest").read_text()
      # It puts this directory first on PATH, so here it must be the stand-ins':
      # the real commands would restart the desktop the tests run on.
      for path, stand_in in (("/opt/everest-macos/source/omarchy", installed), ("/opt/everest-session/bin", root / "bin")):
        self.assertIn(path, text)
        text = text.replace(path, str(stand_in))
      install.write(root / "fork/dev/macos/everest", text, executable=True)
      # Everest is running, and every part of the desktop answers.
      for name, body in (("systemctl", '[[ $2 != "show-environment" ]] || printf "OMARCHY_MACOS_PREFIX=/x\\nOMARCHY_PATH=/x\\nPATH=/usr/bin\\n"; echo "$@" >>$LOG'),
                         ("hyprctl", ""), ("omarchy-restart-shell", 'echo "shell $OMARCHY_PATH" >>$LOG'), ("journalctl", "")):
        install.write(root / "bin" / name, f"#!/bin/bash\n{body}\n", executable=True)
      install.write(installed / "shell/shell.qml", "")

      def apply(name):
        install.write(data / "sources" / name / "shell/shell.qml", "")
        install.write(data / "applied", f"{data / 'sources' / name}\n")

      def undo():
        log.write_text("")
        subprocess.run([root / "fork/dev/macos/everest", "undo"], check=True, capture_output=True,
                       env={"HOME": temporary, "XDG_RUNTIME_DIR": temporary, "PATH": f"{root / 'bin'}:/usr/bin", "LOG": str(log)})
        # The service that locks before sleep has to follow, or it asks a shell that is gone.
        self.assertIn("try-restart omarchy-sleep-lock.service", log.read_text())
        return Path(re.findall(r"^shell (.*)$", log.read_text(), re.M)[0]).name

      for name in "1", "2", "3":
        apply(name)
      user = subprocess.Popen(["sleep", "60"], env={"OMARCHY_PATH": str(data / "sources/3")})
      self.addCleanup(user.wait)
      self.addCleanup(user.kill)
      self.assertEqual(undo(), "2")
      # Something still runs from it, so it stays, but nothing goes back to it.
      self.assertTrue((data / "sources/3").exists())
      # Nor to one that a login has set aside because it never came up.
      apply("35")
      install.write(data / "applied.failed", f"{data / 'sources/35'}\n")
      apply("4")
      self.assertEqual([undo(), undo(), undo()], ["2", "1", "installed"])
      self.assertEqual(sorted(path.name for path in (data / "sources").iterdir()), ["3", "35"])


class Pull(unittest.TestCase):
  def test_finish_refuses_what_is_not_in_the_merge(self):
    with tempfile.TemporaryDirectory() as temporary:
      fork, tree = Path(temporary) / "fork", Path(temporary) / "everest-pull"
      git = lambda where, *words: subprocess.run(["git", "-C", where, "-c", "user.name=a", "-c", "user.email=a@example.org", *words], check=True, capture_output=True, text=True).stdout
      install.write(fork / "dev/macos/everest", (HERE / "everest").read_text(), executable=True)
      # Finishing runs these.
      for name in "dev/macos/test-login-boot.py", "dev/macos/test-laptop-preview.py":
        install.write(fork / name, "")
      install.write(fork / "test/cli", "#!/bin/sh\n", executable=True)
      install.write(fork / "file", "one\n")
      subprocess.run(["git", "init", "-q", "-b", "main", fork], check=True)
      git(fork, "add", "-A")
      git(fork, "commit", "-qm", "base")
      git(fork, "worktree", "add", "-q", "-b", "everest/pull-x", tree)
      install.write(tree / "file", "resolved\n")
      git(tree, "commit", "-qam", "merge")

      finish = lambda: subprocess.run([fork / "dev/macos/everest", "pull", "--finish"], capture_output=True, text=True, cwd=temporary, env={"HOME": temporary, "TMPDIR": temporary, "PATH": "/usr/bin"})
      install.write(tree / "a-fix", "")
      result = finish()
      self.assertNotEqual(result.returncode, 0)
      self.assertIn("a-fix", result.stderr)
      self.assertTrue((tree / "a-fix").exists())
      git(tree, "add", "-A")
      git(tree, "commit", "-qm", "fix")
      self.assertEqual(finish().returncode, 0)
      self.assertTrue((fork / "a-fix").exists() and not tree.exists())


GREETER = """
import QtQuick
Item {
  width: 1600; height: 900
  QtObject {
    id: sddm
    property bool canSuspend: true
    property bool canReboot: true
    property bool canPowerOff: true
    signal loginFailed()
    signal loginSucceeded()
    function login(user, password, session) { console.log("LOGIN", user, session) }
  }
  QtObject { id: keyboard; property bool capsLock: false }
  ListModel {
    id: userModel
    property int lastIndex: 1
    ListElement { name: "first"; realName: "First"; icon: "" }
    ListElement { name: "second"; realName: ""; icon: "" }
  }
  ListModel {
    id: sessionModel
    property int lastIndex: 1
    ListElement { name: "Everest" }
    ListElement { name: "Omarchy" }
  }
  Loader {
    id: theme
    anchors.fill: parent
    source: "@THEME@"
    onStatusChanged: if (status === Loader.Error) Qt.exit(1)
  }
  Timer {
    interval: 300; running: true
    onTriggered: {
      var greeter = theme.item
      greeter.submit()
      greeter.submit()
      sddm.loginFailed()
      console.log("FAILED", greeter.failed, greeter.signingIn)
      greeter.selectUser(greeter.userIndex + 1)
      greeter.selectSession(0)
      greeter.submit()
      Qt.exit(0)
    }
  }
}
"""


@unittest.skipUnless(Path(QML).is_file(), "needs the Qt 6 QML runtime")
class LoginScreen(unittest.TestCase):
  def test_signs_in_the_selected_user_and_session(self):
    with tempfile.TemporaryDirectory() as temporary:
      harness = Path(temporary) / "harness.qml"
      harness.write_text(GREETER.replace("@THEME@", (SOURCES / "sddm/Main.qml").as_uri()))
      environment = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software",
                     "QT_FORCE_STDERR_LOGGING": "1"}
      result = subprocess.run([QML, harness], env=environment, capture_output=True, text=True, timeout=60)
    self.assertEqual(result.returncode, 0, result.stderr)
    events = re.findall(r"(LOGIN .*|FAILED .*)", result.stderr)
    # The last user and session come up selected; a second submit while one is
    # pending is dropped; a failure re-arms; the pickers change what is sent.
    self.assertEqual(events, ["LOGIN second 1", "FAILED true false", "LOGIN first 0"], result.stderr)
    self.assertNotRegex(result.stderr, r"(TypeError|ReferenceError)")


if __name__ == "__main__":
  unittest.main()
