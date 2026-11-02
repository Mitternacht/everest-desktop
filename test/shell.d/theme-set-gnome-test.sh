#!/bin/bash

set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

python3 - "$ROOT" <<'PY'
import configparser
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(sys.argv[1])
with tempfile.TemporaryDirectory(prefix="everest-toolkit-") as temporary:
  scratch = Path(temporary)
  home = scratch / "home"
  config = home / ".config"
  state = home / ".local/state/omarchy/current"
  theme = state / "theme"
  commands = scratch / "bin"
  prefix = scratch / "private sysroot"
  theme.mkdir(parents=True)
  commands.mkdir()
  config.mkdir(parents=True)
  log = scratch / "settings.jsonl"
  stub = commands / "gsettings"
  stub.write_text("#!/usr/bin/python3\nimport json,os,sys\nwith open(os.environ['TEST_GSETTINGS_LOG'],'a') as output: output.write(json.dumps(sys.argv[1:])+'\\n')\n")
  stub.chmod(0o755)
  env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(config), OMARCHY_PATH=str(root),
             OMARCHY_MACOS_PREFIX=str(prefix), DBUS_SESSION_BUS_ADDRESS="test-only",
             TEST_GSETTINGS_LOG=str(log), PATH=str(commands)+":"+str(root / "bin")+":"+os.environ["PATH"])
  for variant in ("Light", "Dark"):
    assets = prefix / "usr/share/themes" / f"Everest-{variant}" / "gtk-4.0"
    assets.mkdir(parents=True)
    for name in ("gtk.css", "gtk-dark.css"):
      (assets / name).write_text("/* test packaged CSS */\n")

  def activate(name, mode="light", success=True):
    (state / "theme.name").write_text(name+"\n")
    (theme / "colors.toml").write_text(f'mode = "{mode}"\nbackground = "#F5F6F8"\n')
    log.write_text("")
    result = subprocess.run(["bash",str(root / "bin/omarchy-theme-set-gnome")],env=env,capture_output=True,text=True)
    assert (result.returncode == 0) == success, result.stderr
    return [json.loads(line) for line in log.read_text().splitlines()]

  def settings(toolkit):
    parser = configparser.ConfigParser()
    parser.read(config / f"gtk-{toolkit}/settings.ini")
    return parser["Settings"]

  css = config / "gtk-4.0/gtk.css"
  css.parent.mkdir()
  unrelated = "/* user customization */\nwindow { color: #123456; }\n"
  css.write_text(unrelated)
  calls = activate("everest")
  assert ["set","org.gnome.desktop.interface","gtk-theme","Adwaita"] in calls
  assert css.read_text() == unrelated
  assert not (config / "gtk-3.0/settings.ini").exists()
  print("ok - stock profiles keep Adwaita policy and untouched user CSS")
  calls = activate("third-party", "unrecognized")
  assert ["set","org.gnome.desktop.interface","color-scheme","prefer-dark"] in calls
  assert ["set","org.gnome.desktop.interface","gtk-theme","Adwaita-dark"] in calls
  print("ok - unrecognized stock appearance metadata retains dark fallback")

  marker = config / "omarchy/everest-toolkit"
  marker.parent.mkdir()
  marker.write_text("enabled\n")
  legacy_settings = config / "gtk-3.0/settings.ini"
  legacy_settings.parent.mkdir()
  legacy_settings.write_text("[Settings]\ngtk-enable-animations=true\n")
  calls = activate("everest")
  expected = (prefix / "usr/share/themes/Everest-Light/gtk-4.0/gtk.css").as_uri()
  assert expected in css.read_text() and "%20" in expected
  assert css.read_text().endswith(unrelated)
  assert css.read_text().count("BEGIN EVEREST TOOLKIT") == 1
  assert ["set","org.gnome.desktop.interface","gtk-theme","Everest-Light"] in calls
  assert settings("3.0")["gtk-theme-name"] == "Everest-Light"
  assert "gtk-enable-animations" not in settings("3.0")
  light_css = css.read_text()
  print("ok - opted-in daylight uses private URI and preserves unrelated CSS")

  calls = activate("everest-dark", "dark")
  assert "Everest-Dark" in css.read_text() and "Everest-Light" in css.read_text()
  assert "@media (prefers-color-scheme: dark)" in css.read_text()
  assert "@media (prefers-color-scheme: light)" in css.read_text()
  assert css.read_text() == light_css
  assert css.read_text().count("BEGIN EVEREST TOOLKIT") == 1
  assert settings("4.0")["gtk-application-prefer-dark-theme"] == "1"
  assert settings("3.0")["gtk-icon-theme-name"] == "Everest"
  assert ["set","org.gnome.desktop.interface","color-scheme","prefer-dark"] in calls
  activate("everest-dark", "dark")
  assert css.read_text().count("BEGIN EVEREST TOOLKIT") == 1
  print("ok - day/night use one adaptive import pair and retint remains idempotent")

  calls = activate("tokyo-night", "dark")
  assert css.read_text() == unrelated
  assert settings("3.0")["gtk-theme-name"] == "Adwaita-dark"
  assert "gtk-icon-theme-name" not in settings("3.0")
  assert ["set","org.gnome.desktop.interface","gtk-theme","Adwaita-dark"] in calls
  print("ok - other themes remove only the owned block and resume stock policy")

  shared = scratch / "shared.css"
  shared.write_text(unrelated)
  css.unlink()
  css.symlink_to(shared)
  activate("everest")
  assert shared.read_text() == unrelated and not css.is_symlink()
  assert css.read_text().endswith(unrelated)
  print("ok - atomic CSS updates never write through package/user symlinks")

  before = css.read_text()
  (prefix / "usr/share/themes/Everest-Dark/gtk-4.0/gtk.css").unlink()
  calls = activate("everest-dark", "dark", success=False)
  assert not calls and css.read_text() == before
  print("ok - missing pinned assets fail before changing CSS or live settings")

  activate("../../arbitrary.css")
  assert css.read_text() == unrelated
  assert "arbitrary" not in css.read_text()
  print("ok - theme data cannot select arbitrary imports or executable hooks")

  marker.unlink()
  direct = subprocess.run(["python3",str(root / "default/gtk/everest-toolkit.py"),"light"],env=env,capture_output=True)
  assert direct.returncode != 0
  print("ok - direct toolkit helper also requires the explicit profile opt-in")
PY
