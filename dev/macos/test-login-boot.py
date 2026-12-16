#!/usr/bin/python3
"""Exercise the Everest splash, login screen and session without installing,
rebooting or signing in."""

import ctypes
import importlib.util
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


def machine(login="sddm", splash="plymouth", greeter=True, splash_support=True, autologin="alex"):
  return install.Machine(login, splash, greeter, splash_support, autologin)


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

  def test_migrated_machine_gets_no_sddm_or_plymouth_steps(self):
    steps, revert, skipped, every = plan(machine("greetd", "omarchy-splash"))
    self.assert_reverted(steps, revert)
    self.assertNotRegex("\n".join(every), r"sddm|plymouth")
    self.assertIn("sudo omarchy-system-login alex", steps)
    self.assertIn("sudo omarchy-system-login alex --autologin", revert)
    # The image drops the look only if it is rebuilt after the files are gone.
    deleted = next(index for index, command in enumerate(revert) if command.startswith("sudo rm -rf"))
    self.assertGreater(revert.index("sudo omarchy-boot-rebuild"), deleted)
    self.assertEqual(skipped, {})
    _, revert, _, every = plan(machine("greetd", "omarchy-splash", autologin=None))
    self.assertNotIn("omarchy-system-login", "\n".join(every))

  def test_without_omarchy_boot_rebuild_nothing_rebuilds_a_boot_image(self):
    for splash in ("plymouth", "omarchy-splash"):
      _, _, skipped, every = plan(machine(splash=splash, login="greetd" if splash == "omarchy-splash" else "sddm"), rebuild=None)
      self.assertNotRegex("\n".join(every), r"mkinitcpio|boot-rebuild|plymouth-set-default-theme")
      self.assertTrue(any("omarchy-boot-rebuild is not installed" in why for why in skipped.values()), skipped)

  def test_omarchy_without_appearance_support_is_not_offered_the_look(self):
    _, _, skipped, every = plan(machine("greetd", "omarchy-splash", greeter=False, splash_support=False))
    self.assertEqual(set(skipped), {"Login screen and session choice", "Boot splash"})
    self.assertNotRegex("\n".join(every), r"/var/lib/omarchy/login|boot-rebuild|omarchy-system-login")

  def test_detects_the_login_screen_and_boot_splash_of_a_system(self):
    with tempfile.TemporaryDirectory() as temporary:
      system = Path(temporary)
      for folder in ("etc/systemd/system", "etc/mkinitcpio.conf.d", "etc/greetd"):
        (system / folder).mkdir(parents=True)
      link = system / "etc/systemd/system/display-manager.service"
      link.symlink_to("/usr/lib/systemd/system/sddm.service")
      (system / "etc/mkinitcpio.conf.d/00-hooks.conf").write_text("HOOKS=(base udev plymouth encrypt)\n")
      self.assertEqual(install.detect_machine(system)[:2], ("sddm", "plymouth"))
      link.unlink()
      link.symlink_to("/usr/lib/systemd/system/greetd.service")
      (system / "etc/mkinitcpio.conf.d/10-splash.conf").write_text("HOOKS=(base udev omarchy-splash encrypt)\n")
      (system / "etc/greetd/config.toml").write_text(
        '[default_session]\ncommand = "greeter alex"\nuser = "greeter"\n\n[initial_session]\ncommand = "login-session"\nuser = "alex"\n')
      found = install.detect_machine(system)
      self.assertEqual((found.login, found.splash, found.autologin_user, found.greeter_support), ("greetd", "omarchy-splash", "alex", False))
      # This checkout's login screen draws the appearance; its native boot
      # splash (omarchy-splashd) takes only the theme's colors.
      (system / "usr/share/omarchy").mkdir(parents=True)
      (system / "usr/share/omarchy/default").symlink_to(HERE.parents[1] / "default")
      (system / "etc/initcpio/install").mkdir(parents=True)
      shutil.copy(HERE.parents[1] / "etc/initcpio/install/omarchy-splash", system / "etc/initcpio/install")
      found = install.detect_machine(system)
      self.assertEqual((found.greeter_support, found.splash_support), (True, False))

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
