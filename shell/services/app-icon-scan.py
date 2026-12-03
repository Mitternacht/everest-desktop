#!/usr/bin/python3
"""Emit context-limited application icons in selected/inherited theme order."""

import configparser
import os
from pathlib import Path
import re
import subprocess


FILE_TYPES = ("-name", "text-x-generic.*", "-o", "-name", "text-x-script.*", "-o", "-name", "application-pdf.*",
              "-o", "-name", "application-zip.*", "-o", "-name", "package-x-generic.*", "-o", "-name", "image-x-generic.*",
              "-o", "-name", "video-x-generic.*", "-o", "-name", "audio-x-generic.*")


def configured_theme(config):
  override = os.environ.get("QS_ICON_THEME", "").strip()
  if override:
    return override
  for toolkit in ("3.0", "4.0"):
    path = config / f"gtk-{toolkit}/settings.ini"
    if path.is_file():
      match = re.search(r"(?m)^\s*gtk-icon-theme-name\s*=\s*(.*?)\s*$", path.read_text())
      if match and match[1].strip('"\' '):
        return match[1].strip('"\' ')
  result = subprocess.run(["gsettings", "get", "org.gnome.desktop.interface", "icon-theme"], capture_output=True, text=True)
  return result.stdout.strip().strip('"\' ') if result.returncode == 0 else ""


def scan(directory, pixmaps=False):
  if not directory.is_dir():
    return []
  args = ["find", str(directory)]
  if pixmaps:
    args += ["-maxdepth", "1"]
  else:
    # GNU find detects directory-link cycles; following shared app directories
    # is required by themes that split light/dark symbolic palettes.
    # With them, the folder and file type icons the Dock draws.
    args += ["-follow", "-type", "f", "(", "-path", "*/apps/*", "-o", "-path", "*/devices/*",
             "-o", "(", "-path", "*/places/*", "-name", "folder*", ")",
             "-o", "(", "-path", "*/mimetypes/*", "(", *FILE_TYPES, ")", ")", ")"]
  args += ["(", "-name", "*.svg", "-o", "-name", "*.png", ")"]
  result = subprocess.run(args, capture_output=True, text=True)
  return result.stdout.splitlines()


def icon_order(item):
  path, directory_index = item
  parts = Path(path).parts
  sizes = [int(match[1]) for part in parts if (match := re.fullmatch(r"(\d+)(?:x\d+)?", part))]
  scalable = "scalable" in parts
  size = max(sizes, default=0)
  return (0 if path.endswith(".svg") else 1, 0 if scalable else 1, -size, directory_index, path)


def main():
  home = Path.home()
  config = Path(os.environ.get("XDG_CONFIG_HOME", str(home / ".config")))
  roots = [home / ".icons", Path(os.environ.get("XDG_DATA_HOME", str(home / ".local/share"))) / "icons"]
  roots += [Path(path) / "icons" for path in os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":") if path]
  roots = list(dict.fromkeys(roots))
  visited = set()
  emitted = set()

  def emit(items):
    for path, _ in sorted(items, key=icon_order):
      if path not in emitted:
        emitted.add(path)
        print(path)

  def visit(theme):
    if not theme or theme in visited or theme in (".", "..") or "/" in theme or "\\" in theme or len(visited) >= 128:
      return
    visited.add(theme)
    items = []
    inherits = None
    for index, root in enumerate(roots):
      directory = root / theme
      items += [(path, index) for path in scan(directory)]
      metadata = directory / "index.theme"
      if inherits is None and metadata.is_file():
        parser = configparser.ConfigParser(interpolation=None, strict=False)
        try:
          parser.read(metadata)
          inherits = parser.get("Icon Theme", "Inherits", fallback="")
        except (configparser.Error, OSError, UnicodeError):
          inherits = ""
    # Finish this theme in both formats before entering any parent. A selected
    # PNG must beat a parent/unrelated SVG, and declared parent order is stable.
    emit(items)
    for parent in (inherits or "").split(","):
      visit(parent.strip())

  visit(configured_theme(config))
  visit("hicolor")
  fallback = []
  for index, directory in enumerate(roots):
    fallback += [(path, index) for path in scan(directory)]
  fallback += [(path, len(roots)) for path in scan(Path("/usr/share/pixmaps"), pixmaps=True)]
  emit(fallback)


if __name__ == "__main__":
  main()
