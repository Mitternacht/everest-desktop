"""Stage the Everest boot splash, login screen and login session, and print the
commands that install and revert them. Nothing outside the staging directory is
written, and nothing is run with privileges."""

import argparse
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
               for name in ["bootstrap", "omarchy", "startup-cursor", "toggles", "macos-plugins", "macos", "macos-shell"]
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


def stage_sddm(fork, root):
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
  write(root / THEME_CONFIG.lstrip("/"), "[Theme]\nCurrent=everest\n")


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
  for name in ("omarchy-boot-rebuild", "limine-mkinitcpio"):
    if shutil.which(name):
      return "sudo " + name
  return "sudo mkinitcpio -P"


def command_blocks(stage, session, user, avatar, face_exists, previous_theme, rebuild):
  """Ordered (title, note, commands). Paths are quoted for pasting into bash."""
  quote = shlex.quote
  staged = lambda path: quote(str(stage / "root") + path)
  copy_file = lambda path: f"sudo install -Dm644 {staged(path)} {quote(path)}"
  trees = [session, PLYMOUTH, SDDM]
  face = f"{FACES}/{user}.face.icon"
  files = [f"test ! -e {quote(session)}",
           "sudo install -d -o root -g root -m 0755 " + " ".join(map(quote, trees))]
  files += [f"sudo cp -rT --no-preserve=ownership {staged(tree)} {quote(tree)}" for tree in trees]
  files += ["sudo chmod -R u=rwX,go=rX " + " ".join(map(quote, trees)),
            copy_file(SESSION_ENTRY), copy_file(DROPIN)]
  if avatar:
    if face_exists:
      files.append(f"sudo cp -n {quote(face)} {quote(face + '.before-everest')}")
    files.append(copy_file(face))
  revert = [f"sudo rm -f {quote(AUTOLOGIN_CONFIG)} {quote(THEME_CONFIG)}",
            f"sudo plymouth-set-default-theme {quote(previous_theme)}",
            rebuild,
            f"sudo rm -f {quote(SESSION_ENTRY)} {quote(DROPIN)}",
            f"sudo rmdir --ignore-fail-on-non-empty {quote(str(PurePosixPath(DROPIN).parent))}"]
  if avatar:
    if face_exists:
      revert.append(f"sudo mv {quote(face + '.before-everest')} {quote(face)}")
    else:
      revert.append(f"sudo rm -f {quote(face)}")
  revert.append("sudo rm -rf " + " ".join(map(quote, trees)))
  return [
    ("1. Copy the files", "Nothing changes for the next boot or login yet, except that the session list gains Everest.", files),
    ("2. Try the login screen in a window", "Runs as you. Close the window to leave. A typed password is not checked.",
     [f"sddm-greeter-qt6 --test-mode --theme {quote(SDDM)}"]),
    ("3. Select the login screen", "Takes effect the next time the login screen starts.", [copy_file(THEME_CONFIG)]),
    ("4. Select the boot splash", "Rebuilds the boot images; let it finish before rebooting.",
     ["sudo plymouth-set-default-theme everest", rebuild]),
    ("5. Optional: show the login screen at boot", "Omarchy signs you in automatically, so without this the login screen appears only after logging out. With it, boot asks for your account password after the disk passphrase.",
     [f"sudo install -Dm644 {quote(str(stage / 'optional' / PurePosixPath(AUTOLOGIN_CONFIG).name))} {quote(AUTOLOGIN_CONFIG)}"]),
    ("Revert", "Puts the previous splash and Omarchy's login screen back and removes every file added above.", revert),
    ("If the login screen is unusable", "From a text console (Ctrl+Alt+F3):",
     [f"sudo rm -f {quote(THEME_CONFIG)} {quote(AUTOLOGIN_CONFIG)}", "sudo systemctl restart sddm"]),
  ]


def document(blocks):
  return "# Install and revert Everest login and boot\n\n" + "\n".join(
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
  destination.mkdir(parents=True)
  try:
    root = destination / "root"
    stage_plymouth(fork, root)
    stage_sddm(fork, root)
    stage_session(fork, root, {"PREFIX": prefix, "SESSION": session, "USER": account.pw_name,
                               "UID": os.getuid(), "MATERIALS": str(materials).lower()})
    if avatar:
      face = root / FACES.lstrip("/") / f"{account.pw_name}.face.icon"
      face.parent.mkdir(parents=True)
      run(["magick", f"{avatar}[0]", "-auto-orient", "-strip", "-resize", "256x256^", "-gravity", "center",
           "-extent", "256x256", f"PNG:{face}"])
      face.chmod(0o644)
    write(destination / "optional" / PurePosixPath(AUTOLOGIN_CONFIG).name, "[Autologin]\nUser=\nSession=\n")
    for path in destination.rglob("*"):
      path.chmod(0o755 if path.is_dir() or path.stat().st_mode & 0o100 else 0o644)
    blocks = command_blocks(destination, session, account.pw_name, avatar,
                            (Path(FACES) / f"{account.pw_name}.face.icon").exists(),
                            current_plymouth_theme(Path(args.plymouth_config)), rebuild_command())
    text = document(blocks)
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
  parser.add_argument("--plymouth-config", default="/etc/plymouth/plymouthd.conf", help=argparse.SUPPRESS)
  try:
    where, commands = stage(parser.parse_args())
  except Exception as error:
    print("install-login-boot:", error, file=sys.stderr)
    sys.exit(1)
  print(commands)
  print(f"These commands are also in {where / 'COMMANDS.md'}. Nothing outside {where} was changed.")
