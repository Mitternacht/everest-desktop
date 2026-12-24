"""Render the artwork of the everest-icons package from the layered icon set.

The package is what an Everest account shows before Omarchy has drawn the icon
set in the account's own theme, and what a program sees that never asks for it.
Its icons are the layered set's (icons/everest/layers), in full color on
Everest's palette, with the same names. Run from the fork after changing a
source, then bump the package's pkgrel:
  python3 -I dev/macos/design/render-package-icons.py
"""
import hashlib
import json
import re
import subprocess
import tempfile
from pathlib import Path

FORK = Path(__file__).resolve().parents[3]
PACKAGE = Path(__file__).resolve().parent / "packages/everest-icons"
COLORS = FORK / "themes/everest-dark/colors.toml"
# Only what is Everest's own: a brand's mark is not this package's to install.
ICONS = {
  "apps": ["peak", "files", "browser", "agent", "terminal", "calculator", "notes", "settings", "calendar", "clock"],
  "places": ["folder", "folder-desktop", "folder-documents", "folder-downloads", "folder-home", "folder-music", "folder-pictures",
             "folder-projects", "folder-public", "folder-remote", "folder-videos", "trash", "trash-full"],
  "mimetypes": ["file", "file-app", "file-archive", "file-audio", "file-code", "file-image", "file-pdf", "file-text", "file-video"],
}


def names_of(icon):
  """The names a source is drawn under. The Trash's two states are one source."""
  source = (FORK / "icons/everest/layers" / f"{icon.removesuffix('-full')}.svg").read_text()
  attribute = "data-empty-names" if icon == "trash" else "data-names"
  return re.search(rf'{attribute}="([^"]*)"', source).group(1).split()


def draw(folder):
  colors = subprocess.run([FORK / "bin/omarchy-theme-color", "--file", COLORS, "--all"], check=True, capture_output=True)
  subprocess.run([FORK / "bin/omarchy-theme-icon-layers", "--appearance", "default", folder / "apps", folder, FORK / "icons/everest"],
                 input=colors.stdout, check=True)


def main():
  artwork = PACKAGE / "artwork"
  for old in [*artwork.glob("*.svg"), *PACKAGE.glob("*.svg")]:
    old.unlink()
  aliases = []
  with tempfile.TemporaryDirectory() as scratch:
    folder = Path(scratch)
    (folder / "apps").mkdir()
    draw(folder)
    for context, icons in ICONS.items():
      for icon in icons:
        name, names = f"everest-{icon}", names_of(icon)
        (artwork / f"{name}.svg").write_bytes((folder / context / f"{names[0]}.svg").read_bytes())
        # makepkg finds local sources by their file name, beside the PKGBUILD.
        (PACKAGE / f"{name}.svg").symlink_to(f"artwork/{name}.svg")
        aliases.append(f"  install_icon {context} {' '.join([name, *(other for other in names if other != name)])}")

  sources = ["LICENSE", *sorted(path.name for path in PACKAGE.glob("*.svg")), "index.theme"]
  sums = [hashlib.sha256((PACKAGE / name).read_bytes()).hexdigest() for name in sources]
  recipe = PACKAGE / "PKGBUILD"
  text = recipe.read_text()
  for array, values in (("source", sources), ("sha256sums", sums)):
    text = re.sub(rf"^{array}=\(.*?^\)", f"{array}=(\n" + "".join(f"  '{value}'\n" for value in values) + ")", text, flags=re.M | re.S)
  text = re.sub(r"(  # Written by render-package-icons\.py\.\n).*?(?=  install -Dm644 \"\$srcdir/LICENSE\")",
                lambda match: match.group(1) + "\n".join(aliases) + "\n", text, flags=re.S)
  recipe.write_text(text)
  print(json.dumps({"icons": len(aliases), "sources": len(sources)}))


if __name__ == "__main__":
  main()
