#!/usr/bin/python3
"""Render toolkit configuration for a new isolated preview profile; never apply it."""

import argparse
import json
from pathlib import Path
import stat


def main():
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("destination", type=Path, help="new or empty profile directory")
  parser.add_argument("--mode", choices=("light", "dark"), default="dark")
  options = parser.parse_args()
  destination = options.destination.absolute()
  home = Path.home().resolve()
  resolved = destination.resolve()
  live_config = home / ".config"
  if destination.is_symlink() or resolved in (home, live_config) or live_config in resolved.parents:
    parser.error("use an empty staging directory, not the live home/configuration")
  if destination.exists() and any(destination.iterdir()):
    parser.error("destination must be empty; profile seeding owns backup and replacement")
  destination.mkdir(parents=True, exist_ok=True)
  variant = options.mode.title()
  icon_theme = "Everest"
  settings = (
    "[Settings]\n"
    f"gtk-theme-name=Everest-{variant}\n"
    f"gtk-icon-theme-name={icon_theme}\n"
    "gtk-font-name=Sans 10\n"
    "gtk-decoration-layout=close,minimize,maximize:\n"
    f"gtk-application-prefer-dark-theme={int(options.mode == 'dark')}\n"
  )
  for toolkit in ("3.0", "4.0"):
    config = destination / f".config/gtk-{toolkit}"
    config.mkdir(parents=True)
    (config / "settings.ini").write_text(settings)
  # The normal serialized retint maintains managed imports at each theme
  # activation, including private-prefix URIs. No fixed-mode CSS is seeded.
  marker = destination / ".config/omarchy/everest-toolkit"
  marker.parent.mkdir(parents=True)
  marker.write_text("enabled\n")
  chromium = destination / ".config/chromium/Default/Preferences"
  chromium.parent.mkdir(parents=True)
  chromium.write_text(json.dumps({"browser": {"custom_chrome_frame": False}}, indent=2) + "\n")
  apply = destination / "apply-toolkit"
  apply.write_text(
    "#!/bin/bash\n"
    "set -euo pipefail\n"
    "if (( EUID == 0 )) || [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then\n"
    "  printf '%s\\n' 'Run inside the preview user desktop DBus session.' >&2\n"
    "  exit 1\n"
    "fi\n"
    f"OMARCHY_THEME_WAIT=1 omarchy theme set '{'everest-dark' if options.mode == 'dark' else 'everest'}'\n"
  )
  apply.chmod(apply.stat().st_mode | stat.S_IXUSR)
  print(f"Rendered {options.mode} toolkit profile at {destination}; nothing applied")


if __name__ == "__main__":
  main()
