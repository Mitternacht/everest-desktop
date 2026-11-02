"""Seed/restore only the dedicated preview user's files, keeping versioned backups."""

import argparse
import datetime
import json
import os
from pathlib import Path
import pwd
import re
import shutil
import subprocess
import sys

PREFIX = Path("@@PREFIX@@")
USER = "@@USER@@"
DAILY_UID = @@DAILY_UID@@
TARGETS = [".bashrc", ".bash_profile", ".profile", ".XCompose", ".config/hyprland-mimeapps.list", ".config/hypr", ".config/omarchy",
           ".config/foot", ".config/alacritty", ".config/kitty", ".config/ghostty",
           ".config/uwsm", ".config/gtk-3.0", ".config/gtk-4.0", ".config/xdg-desktop-portal",
           ".config/chromium/Default/Preferences",
           r".config/systemd/user/wayland-wm@start\x2dhyprland.service.d",
           ".local/state/omarchy"]


def present(path):
  return path.exists() or path.is_symlink()


def copy(source, target):
  target.parent.mkdir(parents=True, exist_ok=True)
  if source.is_symlink():
    target.symlink_to(os.readlink(source))
  elif source.is_dir():
    shutil.copytree(source, target, symlinks=True)
  else:
    shutil.copy2(source, target)


def safe_parent(path, home):
  # A leaf symlink can be backed up and replaced, but its parents must never
  # redirect the seed/restore outside this account's own home.
  for parent in path.parents:
    if parent == home:
      return
    if parent.is_symlink():
      raise RuntimeError(f"refusing symlink parent of preview configuration: {parent}")
  raise RuntimeError(f"preview configuration is outside HOME: {path}")


def require_chromium_closed():
  # Chromium may retain background processes after its last window closes.
  # Do not race its Preferences writer, even in this separate account.
  for process in Path("/proc").iterdir():
    if process.name.isdecimal():
      try:
        if process.stat().st_uid == os.getuid() and (process / "comm").read_text().strip() in ("chromium", "chrome"):
          raise RuntimeError("Close Chromium, including its background processes, before seed/restore")
      except (FileNotFoundError, PermissionError, ProcessLookupError):
        continue


def seed(home, prefix, *, restore=None, if_needed=False):
  state = home / ".local/state/everest-preview"
  marker = state / "seeded.json"
  manifest = json.loads((prefix / "session/manifest.json").read_text())
  for relative in TARGETS + [".local/state/everest-preview/seeded.json"]:
    safe_parent(home / relative, home)
  chromium_preferences = None
  chromium = home / ".config/chromium/Default/Preferences"
  if not restore and chromium.exists():
    chromium_preferences = json.loads(chromium.read_text())
    if not isinstance(chromium_preferences, dict) or not isinstance(chromium_preferences.get("browser", {}), dict):
      raise RuntimeError("Chromium Preferences must be a JSON object with an object browser field")
    chromium_preferences.setdefault("browser", {})["custom_chrome_frame"] = False
  if restore:
    if not re.fullmatch(r"[0-9TZ.-]+", restore):
      raise RuntimeError("invalid backup name")
    backup = state / "backups" / restore
    records = json.loads((backup / "manifest.json").read_text())
    if [record["path"] for record in records] != TARGETS:
      raise RuntimeError("backup target manifest does not match this preview")
    displaced = backup / ("displaced-" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ"))
    displaced.mkdir()
    for index, record in enumerate(records):
      target = home / record["path"]
      if present(target):
        target.rename(displaced / str(index))
      if record["existed"]:
        copy(backup / str(index), target)
    if marker.exists():
      marker.rename(displaced / "seeded.json")
    # A backup taken over a seeded profile carries that bundle's marker, so the
    # next start keeps it (same bundle) or asks for an explicit reseed. A
    # pre-preview backup has none and is seeded again on the next start.
    if (backup / "seeded.json").exists():
      shutil.copy2(backup / "seeded.json", marker)
    print("Restored backup. Displaced preview files:", displaced)
    return
  if if_needed and marker.exists():
    if json.loads(marker.read_text()).get("bundle_id") == manifest["bundle_id"]:
      return
    raise RuntimeError("Preview bundle changed. Run seed-user.py explicitly to back up and reseed this test account")
  name = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
  backup = state / "backups" / name
  backup.mkdir(parents=True)
  records = []
  for index, relative in enumerate(TARGETS):
    target = home / relative
    existed = present(target)
    if existed:
      copy(target, backup / str(index))
    records.append({"path": relative, "existed": existed})
  (backup / "manifest.json").write_text(json.dumps(records, indent=2) + "\n")
  if marker.exists():
    shutil.copy2(marker, backup / "seeded.json")
  displaced = backup / "seed-replaced"
  displaced.mkdir()
  for index, relative in enumerate(TARGETS):
    target = home / relative
    if present(target):
      target.rename(displaced / str(index))
    source = prefix / "profile/home" / relative
    if present(source):
      if relative == ".config/chromium/Default/Preferences" and records[index]["existed"]:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(json.dumps(chromium_preferences, indent=2) + "\n")
      else:
        copy(source, target)
  state.mkdir(parents=True, exist_ok=True)
  marker.write_text(json.dumps({"bundle_id": manifest["bundle_id"], "backup": name}, indent=2) + "\n")
  print("Preview user configuration backed up to:", backup)


def main():
  arguments = argparse.ArgumentParser(description=__doc__)
  arguments.add_argument("--if-needed", action="store_true")
  arguments.add_argument("--restore", help="backup name to restore, preserving displaced files")
  options = arguments.parse_args()
  account = pwd.getpwuid(os.getuid())
  if os.geteuid() != os.getuid() or os.getuid() in (0, DAILY_UID) or account.pw_name != USER or Path.home() != Path(account.pw_dir):
    raise RuntimeError("Run only as the dedicated preview account with its own HOME")
  runtime = Path("/run/user") / str(os.getuid())
  if (runtime / "bus").exists():
    environment = os.environ.copy()
    environment.update({"XDG_RUNTIME_DIR": str(runtime), "DBUS_SESSION_BUS_ADDRESS": "unix:path=" + str(runtime / "bus")})
    if subprocess.run(["/usr/bin/uwsm", "check", "is-active", "-q"], env=environment, capture_output=True).returncode == 0:
      raise RuntimeError("Stop the preview with uwsm stop before seeding or restoring its configuration")
  require_chromium_closed()
  seed(Path.home(), PREFIX, restore=options.restore, if_needed=options.if_needed)


if __name__ == "__main__":
  try:
    main()
  except Exception as error:
    print("preview seed:", error, file=sys.stderr)
    sys.exit(1)
