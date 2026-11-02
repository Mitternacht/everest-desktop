#!/usr/bin/python3
"""Maintain only the opted-in preview profile's toolkit settings and CSS blocks."""

import configparser
import io
import os
from pathlib import Path
import re
import sys
import tempfile

BEGIN = "/* BEGIN EVEREST TOOLKIT */"
END = "/* END EVEREST TOOLKIT */"
BLOCK = re.compile(r"(?ms)^/\* BEGIN EVEREST TOOLKIT \*/\n.*?^/\* END EVEREST TOOLKIT \*/\n?")
LEGACY = re.compile(r'^/\* Everest preview-owned configuration\. \*/\n@import url\("file:///[^"\n]*/Everest-(?:Light|Dark)/gtk-4\.0/gtk(?:-dark)?\.css"\);\n?')


def write_atomic(path, contents):
  path.parent.mkdir(parents=True, exist_ok=True)
  mode = (path.stat().st_mode & 0o777) if path.exists() and not path.is_symlink() else 0o644
  with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as temporary:
    temporary.write(contents)
    temporary_path = Path(temporary.name)
  try:
    temporary_path.chmod(mode)
    temporary_path.replace(path)
  finally:
    temporary_path.unlink(missing_ok=True)


def main():
  choice = sys.argv[1] if len(sys.argv) == 2 else ""
  if choice not in ("light", "dark", "stock-light", "stock-dark"):
    raise RuntimeError("unsupported toolkit appearance")
  config = Path(os.environ.get("XDG_CONFIG_HOME", str(Path.home() / ".config")))
  marker = config / "omarchy/everest-toolkit"
  if not marker.is_file() or marker.read_text().strip() != "enabled":
    raise RuntimeError("Everest toolkit requires the dedicated profile's explicit opt-in")
  mode = choice.removeprefix("stock-")
  everest = not choice.startswith("stock-")
  theme = f"Everest-{mode.title()}" if everest else ("Adwaita" if mode == "light" else "Adwaita-dark")
  prefix = Path(os.environ.get("OMARCHY_MACOS_PREFIX") or "/")
  sources = {appearance: prefix / "usr/share/themes" / f"Everest-{appearance.title()}" / "gtk-4.0/gtk.css"
             for appearance in ("light", "dark")}
  if everest and not all(path.is_file() for path in sources.values()):
    raise RuntimeError("install both pinned Everest GTK appearances before activation")
  # Preserve unrelated custom CSS. An atomic replacement never writes through
  # an existing symlink into a shared/private package's stylesheet.
  for name in ("gtk.css", "gtk-dark.css"):
    path = config / "gtk-4.0" / name
    previous = path.read_text() if path.exists() else ""
    remaining = LEGACY.sub("", BLOCK.sub("", previous))
    # GTK4.20+ binds its user provider's media scheme to GtkSettings. One stable
    # stylesheet can switch live; rewriting single-appearance imports cannot.
    block = ""
    if everest:
      block = BEGIN + "\n"
      for appearance, source in sources.items():
        block += f'@media (prefers-color-scheme: {appearance}) {{\n  @import url("{source.absolute().as_uri()}");\n}}\n'
      block += END + "\n"
    if block + remaining != previous:
      write_atomic(path, block + remaining)
  for toolkit in ("3.0", "4.0"):
    path = config / f"gtk-{toolkit}/settings.ini"
    settings = configparser.ConfigParser(interpolation=None)
    settings.optionxform = str
    if path.exists():
      settings.read_string(path.read_text())
    if not settings.has_section("Settings"):
      settings.add_section("Settings")
    settings["Settings"]["gtk-theme-name"] = theme
    settings["Settings"]["gtk-application-prefer-dark-theme"] = str(int(mode == "dark"))
    # Migrate the initial preview seed's force-on value. Keep an explicit
    # force-off preference, and otherwise let the system own reduced motion.
    if settings["Settings"].get("gtk-enable-animations", "").lower() in ("1", "true"):
      settings["Settings"].pop("gtk-enable-animations")
    if everest:
      settings["Settings"]["gtk-icon-theme-name"] = "Everest"
    else:
      settings["Settings"].pop("gtk-icon-theme-name", None)
    stream = io.StringIO()
    settings.write(stream, space_around_delimiters=False)
    write_atomic(path, stream.getvalue())


if __name__ == "__main__":
  try:
    main()
  except Exception as error:
    print(f"Everest toolkit: {error}", file=sys.stderr)
    sys.exit(1)
