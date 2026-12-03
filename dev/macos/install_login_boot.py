"""Stage the Everest boot splash, login screen and login session, and print the
commands that install and revert them. The commands follow the machine: SDDM or
greetd, Plymouth or omarchy-splash in the boot image. Nothing outside the
staging directory is written, and nothing is run with privileges."""

import argparse
import collections
import datetime
import json
import os
from pathlib import Path, PurePosixPath
import pwd
import re
import shlex
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True
PLYMOUTH = "/usr/share/plymouth/themes/everest"
SDDM = "/usr/share/sddm/themes/everest"
FACES = "/usr/share/sddm/faces"
SESSION_ENTRY = "/usr/local/share/wayland-sessions/everest.desktop"
DROPIN = r"/etc/systemd/user/wayland-wm@start\x2dhyprland.service.d/10-everest-keep-shell.conf"
THEME_CONFIG = "/etc/sddm.conf.d/zz-everest-theme.conf"
# SDDM reads every file in sddm.conf.d in name order, so these sort after
# Omarchy's own theme and autologin choices and are undone by removing them.
AUTOLOGIN_CONFIG = "/etc/sddm.conf.d/zz-everest-no-autologin.conf"
# On greetd and omarchy-splash, Omarchy's own login screen and splash draw
# Everest from this directory (default/splash/ui/Appearance.qml).
APPEARANCE = "/var/lib/omarchy/login/appearance"
DEFAULT_SESSION = "/var/lib/omarchy/login/session"

# What the machine runs: the login manager ("sddm", "greetd" or None), what
# draws the boot splash ("plymouth", "omarchy-splash" or None), whether the
# installed Omarchy can draw an appearance and start the Everest session, and
# the user greetd signs in at boot without asking.
Machine = collections.namedtuple("Machine", "login splash greeter_support splash_support autologin_user")
SYSTEM_ROOTS = ("/etc", "/usr", "/opt", "/bin", "/sbin", "/lib", "/lib64", "/boot", "/root", "/proc", "/sys", "/dev", "/run")


def run(arguments):
  result = subprocess.run([str(argument) for argument in arguments], capture_output=True, text=True)
  if result.returncode:
    raise RuntimeError(f"command failed ({result.returncode}): {arguments[0]}\n{(result.stdout + result.stderr).strip()}")
  return result.stdout.strip()


def render(text, values):
  for key, value in values.items():
    text = text.replace("@@" + key + "@@", str(value))
  if re.search(r"@@[A-Z_]+@@", text):
    raise RuntimeError("unresolved session template token")
  return text


def write(path, content, executable=False):
  path.parent.mkdir(parents=True, exist_ok=True)
  path.write_text(content)
  path.chmod(0o755 if executable else 0o644)


def check_bundle(bundle):
  """The installed (or staged) private prefix the session will start."""
  manifest_path = bundle / "session/manifest.json"
  if not manifest_path.is_file():
    raise RuntimeError(f"no Everest native bundle at {bundle}; install the reviewed preview prefix first")
  manifest = json.loads(manifest_path.read_text())
  materials = manifest.get("materials_opt_in") is True
  required = ["usr/bin/Hyprland", "usr/bin/hyprctl", "usr/bin/start-hyprland", "session/check-native.py",
              "source/omarchy/bin/omarchy-launch-shell", "source/omarchy/bin/omarchy-powerprofiles-init",
              "source/omarchy/bin/omarchy-hyprland-monitor-watch"]
  required += [f"source/omarchy/default/hypr/{name}.lua"
               for name in ["bootstrap", "omarchy", "toggles", "macos-plugins", "macos", "macos-shell"]
               + (["macos-materials"] if materials else [])]
  missing = [relative for relative in required if not (bundle / relative).is_file()]
  if missing:
    raise RuntimeError("the native bundle lacks what the session starts: " + ", ".join(missing))
  # The session refuses to start on this same check, so say so now.
  run([sys.executable, "-I", "-B", bundle / "session/check-native.py", bundle])
  return manifest, materials


def stage_plymouth(fork, root):
  source = fork / "dev/macos/login-boot/plymouth"
  theme = root / PLYMOUTH.lstrip("/")
  theme.mkdir(parents=True)
  for name in ("everest.plymouth", "everest.script"):
    shutil.copyfile(source / name, theme / name)
  # Kept in full colour: a 256-colour copy bands the sky, whose grain exists to
  # prevent that. It adds about 5 MB to each boot image.
  shutil.copyfile(fork / "themes/everest-dark/backgrounds/00-alpenglow.png", theme / "background.png")
  run(["rsvg-convert", "-w", "256", "-h", "256", fork / "shell/Ui/assets/everest-peak.svg", "-o", theme / "mark.png"])
  for name in ("wordmark", "track", "fill", "entry", "lock", "bullet"):
    run(["rsvg-convert", source / f"{name}.svg", "-o", theme / f"{name}.png"])


def stage_sddm(fork, root, preview_user=None):
  source = fork / "dev/macos/login-boot/sddm"
  theme = root / SDDM.lstrip("/")
  theme.mkdir(parents=True)
  for name in ("Main.qml", "metadata.desktop", "theme.conf"):
    shutil.copyfile(source / name, theme / name)
  wallpaper = fork / "themes/everest-dark/backgrounds/00-alpenglow.png"
  shutil.copyfile(wallpaper, theme / "background.png")
  shutil.copyfile(fork / "shell/Ui/assets/everest-peak.svg", theme / "everest-peak.svg")
  run(["magick", wallpaper, "-strip", "-resize", "1280x", "-blur", "0x18", "-modulate", "105,115",
       "-quality", "88", theme / "background-blur.jpg"])
  # The preview account is for its own text-console session. Offered here, it
  # was preselected as the last greeter login and signed in to a session it is
  # not set up for, which left the machine stuck.
  hidden = f"\n[Users]\nHideUsers={preview_user}\n" if preview_user else ""
  write(root / THEME_CONFIG.lstrip("/"), "[Theme]\nCurrent=everest\n" + hidden)


def stage_appearance(fork, root, avatar):
  appearance = root / APPEARANCE.lstrip("/")
  appearance.mkdir(parents=True)
  write(appearance / "colors", "background=#0b1020\nforeground=#e8edf1\naccent=#a8cedf\nerror=#d3aa91\n")
  wallpaper = fork / "themes/everest-dark/backgrounds/00-alpenglow.png"
  shutil.copyfile(wallpaper, appearance / "wallpaper.png")
  # PNG throughout: the boot image carries no other picture plugin.
  run(["magick", wallpaper, "-strip", "-resize", "640x", "-blur", "0x9", "-modulate", "105,115", appearance / "wallpaper-blur.png"])
  run(["rsvg-convert", "-w", "256", "-h", "256", fork / "shell/Ui/assets/everest-peak.svg", "-o", appearance / "mark.png"])
  run(["rsvg-convert", fork / "dev/macos/login-boot/plymouth/wordmark.svg", "-o", appearance / "wordmark.png"])
  if avatar:
    run(["magick", f"{avatar}[0]", "-auto-orient", "-strip", "-resize", "256x256^", "-gravity", "center", "-extent", "256x256",
         "(", "-size", "256x256", "xc:none", "-fill", "white", "-draw", "circle 127.5,127.5 127.5,0.5", ")",
         "-compose", "DstIn", "-composite", f"PNG32:{appearance / 'face.png'}"])


def detect_machine(system):
  """Read, without privileges, which login screen and boot splash system uses."""
  link = system / "etc/systemd/system/display-manager.service"
  target = Path(os.readlink(link)).name if link.is_symlink() else ""
  login = {"sddm.service": "sddm", "greetd.service": "greetd"}.get(target)
  configuration = system / "etc/greetd/config.toml"
  try:
    greetd = configuration.read_text()
  except OSError:
    greetd = ""
  autologin = re.search(r'^\[initial_session\][^\[]*?^user = "([a-z_][a-z0-9_-]*)"$', greetd, re.MULTILINE)
  # The HOOKS mkinitcpio would build with, as omarchy-update-boot-splash reads them.
  files = [system / "etc/mkinitcpio.conf", *sorted((system / "etc/mkinitcpio.conf.d").glob("*.conf"))]
  result = subprocess.run(["bash", "-c", 'source <(cat -- "$@" 2>/dev/null) && echo "${HOOKS[*]}"', "hooks",
                           *[str(path) for path in files if path.is_file()]], capture_output=True, text=True, stdin=subprocess.DEVNULL)
  hooks = result.stdout.split()
  splash = next((name for name in ("omarchy-splash", "plymouth") if name in hooks), None)
  def mentions(relative, text):
    path = system / relative
    return path.is_file() and text in path.read_text()
  packaged = "usr/share/omarchy/default/splash"
  greeter_support = ((system / packaged / "ui/Appearance.qml").is_file()
                     and mentions(f"{packaged}/login-session", "/opt/everest-session/start"))
  splash_support = mentions("etc/initcpio/install/omarchy-splash", APPEARANCE)
  return Machine(login, splash, greeter_support, splash_support, autologin[1] if autologin else None)


def stage_session(fork, root, values):
  source = fork / "dev/macos/login-boot/session"
  private = root / values["SESSION"].lstrip("/")
  for template, relative, executable in (("start", "start", True), ("guard", "guard", False),
                                         ("environment", "environment", False), ("hyprland.lua", "hyprland.lua", False),
                                         ("uwsm-env", "xdg/uwsm/env.d/99-everest-session", False),
                                         ("Hyprland", "bin/Hyprland", True), ("start-hyprland", "bin/start-hyprland", True),
                                         ("hyprctl", "bin/hyprctl", True)):
    write(private / relative, render((source / template).read_text(), values), executable)
  write(root / SESSION_ENTRY.lstrip("/"), render((source / "everest.desktop").read_text(), values))
  write(root / DROPIN.lstrip("/"), (source / "keep-shell.conf").read_text())


def current_plymouth_theme(configuration):
  try:
    match = re.search(r"^\s*Theme\s*=\s*([A-Za-z0-9_.-]+)\s*$", configuration.read_text(), re.MULTILINE)
  except OSError:
    match = None
  # Restaging over an installed Everest must still revert to Omarchy's splash.
  return match[1] if match and match[1] != "everest" else "omarchy"


def rebuild_command():
  # The one rebuild that keeps every boot loader current (docs/boot.md).
  return "sudo omarchy-boot-rebuild" if shutil.which("omarchy-boot-rebuild") else None


def command_blocks(stage, session, user, avatar, face_exists, previous_theme, rebuild, machine, default_session_exists=False):
  """Ordered (title, note, commands), and the steps this machine cannot take
  with why. Paths are quoted for pasting into bash."""
  quote = shlex.quote
  staged = lambda path: quote(str(stage / "root") + path)
  copy_file = lambda path: f"sudo install -Dm644 {staged(path)} {quote(path)}"
  skipped = []
  trees, files, before, after, removed = [session], [copy_file(DROPIN)], [], [], [DROPIN]
  steps = []
  appearance = False

  if machine.login == "sddm":
    trees.append(SDDM)
    files.append(copy_file(SESSION_ENTRY))
    removed.append(SESSION_ENTRY)
    face = f"{FACES}/{user}.face.icon"
    if avatar:
      if face_exists:
        files.append(f"sudo cp -n {quote(face)} {quote(face + '.before-everest')}")
        after.append(f"sudo mv {quote(face + '.before-everest')} {quote(face)}")
      else:
        removed.append(face)
      files.append(copy_file(face))
    steps.append(("Select the login screen", "Takes effect the next time the login screen starts.", [copy_file(THEME_CONFIG)]))
    steps.append(("Optional: show the login screen at boot", "Omarchy signs you in automatically, so without this the login screen appears only after logging out. With it, boot asks for your account password after the disk passphrase.",
                  [f"sudo install -Dm644 {quote(str(stage / 'optional' / PurePosixPath(AUTOLOGIN_CONFIG).name))} {quote(AUTOLOGIN_CONFIG)}"]))
    before.append(f"sudo rm -f {quote(AUTOLOGIN_CONFIG)} {quote(THEME_CONFIG)}")
  elif machine.login == "greetd":
    if machine.greeter_support:
      appearance = True
      steps.append(("Optional: make Everest the default session", "The login screen starts on it, and autologin starts it. If Everest cannot start, you get Omarchy.",
                    [f"sudo install -Dm644 {quote(str(stage / 'optional/session'))} {quote(DEFAULT_SESSION)}"]))
      if default_session_exists:
        skipped.append(("Previous default session", f"{DEFAULT_SESSION} already exists. The revert removes it; set it again afterwards if you wrote it yourself."))
      before.append(f"sudo rm -f {quote(DEFAULT_SESSION)}")
      if machine.autologin_user:
        steps.append(("Optional: show the login screen at boot", f"greetd signs {machine.autologin_user} in at boot. This makes it ask for the account password instead.",
                      [f"sudo omarchy-system-login {quote(machine.autologin_user)}"]))
        before.append(f"sudo omarchy-system-login {quote(machine.autologin_user)} --autologin")
    else:
      skipped.append(("Login screen and session choice", "greetd runs the installed Omarchy's login screen, which cannot draw Everest or start its session. Install this fork's omarchy and omarchy-settings packages, then stage again."))
  else:
    skipped.append(("Login screen", "Neither SDDM nor greetd is this machine's display manager."))

  if machine.splash == "plymouth":
    if rebuild:
      trees.append(PLYMOUTH)
      steps.append(("Select the boot splash", "Rebuilds the boot images; let it finish before rebooting.",
                    ["sudo plymouth-set-default-theme everest", rebuild]))
      before += [f"sudo plymouth-set-default-theme {quote(previous_theme)}", rebuild]
    else:
      skipped.append(("Boot splash", "omarchy-boot-rebuild is not installed, and it is the only rebuild that keeps every boot loader current. The splash is left as it is; update Omarchy, then stage again."))
  elif machine.splash == "omarchy-splash":
    if not machine.splash_support:
      skipped.append(("Boot splash", "The boot image draws omarchy-splash, and the installed hook cannot carry an appearance. Install this fork's omarchy-settings package, then stage again. Plymouth themes do not apply here."))
    elif rebuild:
      appearance = True
      steps.append(("Draw the boot splash as Everest", "Rebuilds the boot images; let it finish before rebooting.", [rebuild]))
    else:
      skipped.append(("Boot splash rebuild", "omarchy-boot-rebuild is not installed, so no rebuild is printed. The splash keeps its look until the images are next rebuilt, which includes an installed appearance."))
  else:
    skipped.append(("Boot splash", "The boot image names neither plymouth nor omarchy-splash."))

  if appearance:
    trees.append(APPEARANCE)
  quoted = " ".join(map(quote, trees))
  copy = [f"test ! -e {quote(session)}", "sudo install -d -o root -g root -m 0755 " + quoted]
  copy += [f"sudo cp -rT --no-preserve=ownership {staged(tree)} {quote(tree)}" for tree in trees]
  copy += ["sudo chmod -R u=rwX,go=rX " + quoted, *files]

  revert = before + ["sudo rm -f " + " ".join(map(quote, removed)),
                     f"sudo rmdir --ignore-fail-on-non-empty {quote(str(PurePosixPath(DROPIN).parent))}",
                     *after, "sudo rm -rf " + quoted]
  # The splash image is rebuilt once the appearance is gone from the root.
  if machine.splash == "omarchy-splash" and machine.splash_support and rebuild:
    revert.append(rebuild)

  blocks = [("Copy the files", "Installs the Everest session" + (", and the look that greetd's login screen and the next boot image read." if appearance else ". Nothing else changes yet."), copy), *steps]
  blocks = [(f"{number}. {title}", note, commands) for number, (title, note, commands) in enumerate(blocks, 1)]
  blocks.append(("Revert", "Undoes the steps above and removes every file they added.", revert))
  if machine.login == "sddm":
    blocks.append(("If the login screen is unusable", "From a text console (Ctrl+Alt+F3):",
                   [f"sudo rm -f {quote(THEME_CONFIG)} {quote(AUTOLOGIN_CONFIG)}", "sudo systemctl restart sddm"]))
  elif appearance:
    blocks.append(("If the login screen is unusable", "From a text console (Ctrl+Alt+F3):",
                   [f"sudo rm -rf {quote(APPEARANCE)} {quote(DEFAULT_SESSION)}", "sudo systemctl restart greetd"]))
  return blocks, skipped


def document(blocks, skipped):
  text = "# Install and revert Everest login and boot\n\n"
  if skipped:
    text += "## Not offered on this machine\n\n" + "".join(f"- **{title}:** {why}\n" for title, why in skipped) + "\n"
  return text + "\n".join(
    f"## {title}\n\n{note}\n\n```bash\n" + "\n".join(commands) + "\n```\n" for title, note, commands in blocks)


def stage(args):
  if os.geteuid() == 0:
    raise RuntimeError("staging requires no privileges; run as the daily user")
  fork = Path(args.fork).expanduser().resolve()
  destination = Path(args.destdir).expanduser().resolve()
  prefix, session = str(PurePosixPath(args.prefix)), str(PurePosixPath(args.session_prefix))
  for value in (prefix, session):
    if not re.fullmatch(r"/opt/[A-Za-z0-9_-]+", value):
      raise RuntimeError("private prefixes must be one directory directly below /opt")
  if prefix == session:
    raise RuntimeError("the session needs its own prefix, apart from the native bundle")
  if destination.exists() or destination == Path("/") or any(destination.is_relative_to(path) for path in SYSTEM_ROOTS):
    raise RuntimeError("destdir must be a new directory outside the live system")
  account = pwd.getpwuid(os.getuid())
  if not re.fullmatch(r"[a-z_][a-z0-9_-]{0,30}", account.pw_name):
    raise RuntimeError("unsupported account name: " + account.pw_name)
  bundle = Path(args.bundle or prefix).expanduser().resolve()
  manifest, materials = check_bundle(bundle)
  if account.pw_name == manifest.get("test_user"):
    raise RuntimeError("run this as the daily user, not the preview account")
  avatar = Path(args.avatar).expanduser() if args.avatar else next(
    (path for path in (Path(account.pw_dir) / ".face.icon", Path(account.pw_dir) / ".face") if path.is_file()), None)
  if avatar and not avatar.is_file():
    raise RuntimeError(f"avatar not found: {avatar}")
  machine = detect_machine(Path(args.system_root))
  destination.mkdir(parents=True)
  try:
    root = destination / "root"
    stage_plymouth(fork, root)
    stage_sddm(fork, root, manifest.get("test_user"))
    stage_appearance(fork, root, avatar)
    stage_session(fork, root, {"PREFIX": prefix, "SESSION": session, "USER": account.pw_name,
                               "UID": os.getuid(), "MATERIALS": str(materials).lower()})
    if avatar:
      face = root / FACES.lstrip("/") / f"{account.pw_name}.face.icon"
      face.parent.mkdir(parents=True)
      run(["magick", f"{avatar}[0]", "-auto-orient", "-strip", "-resize", "256x256^", "-gravity", "center",
           "-extent", "256x256", f"PNG:{face}"])
      face.chmod(0o644)
    write(destination / "optional" / PurePosixPath(AUTOLOGIN_CONFIG).name, "[Autologin]\nUser=\nSession=\n")
    write(destination / "optional/session", "everest\n")
    for path in destination.rglob("*"):
      path.chmod(0o755 if path.is_dir() or path.stat().st_mode & 0o100 else 0o644)
    blocks, skipped = command_blocks(destination, session, account.pw_name, avatar,
                                     (Path(FACES) / f"{account.pw_name}.face.icon").exists(),
                                     current_plymouth_theme(Path(args.system_root) / "etc/plymouth/plymouthd.conf"),
                                     rebuild_command(), machine, (Path(args.system_root) / DEFAULT_SESSION.lstrip("/")).exists())
    text = document(blocks, skipped)
    text += (f"\nStaged {datetime.datetime.now().astimezone().isoformat(timespec='seconds')} for {account.pw_name}, "
             f"native bundle {manifest.get('bundle_id', 'unknown')} (source {str(manifest.get('source_commit', 'unknown'))[:9]}).\n")
    write(destination / "COMMANDS.md", text)
  except BaseException:
    shutil.rmtree(destination, ignore_errors=True)
    raise
  return destination, text


if __name__ == "__main__":
  parser = argparse.ArgumentParser(description=__doc__)
  default = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "everest-login-boot"
  parser.add_argument("--destdir", default=str(default / datetime.datetime.now().strftime("%Y%m%d-%H%M%S")), help="new staging directory")
  parser.add_argument("--fork", default=str(Path(__file__).resolve().parents[2]), help="fork checkout holding the theme sources")
  parser.add_argument("--prefix", default="/opt/everest-macos", help="installed native bundle the session starts")
  parser.add_argument("--bundle", help="read the native bundle here instead of --prefix, for a bundle not yet installed")
  parser.add_argument("--session-prefix", default="/opt/everest-session", help="where the session's own files will be installed")
  parser.add_argument("--avatar", help="picture for the login screen; ~/.face.icon or ~/.face by default")
  parser.add_argument("--system-root", default="/", help=argparse.SUPPRESS)
  try:
    where, commands = stage(parser.parse_args())
  except Exception as error:
    print("install-login-boot:", error, file=sys.stderr)
    sys.exit(1)
  print(commands)
  print(f"These commands are also in {where / 'COMMANDS.md'}. Nothing outside {where} was changed.")
