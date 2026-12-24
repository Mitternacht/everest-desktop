"""Render the Everest Summit icon artwork: glass app tiles, blue folders and paper file icons.

Writes the first-party SVGs the everest-icons package installs (everest-peak stays
hand-drawn). Run from the fork, then bump the package's pkgrel and checksums:
  python3 -I dev/macos/design/render-summit-icons.py dev/macos/design/packages/everest-icons
"""
import sys
from pathlib import Path

HEAD = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'


def gradient(gid, top, bottom, x2="0.35", y2="1"):
  return (f'<linearGradient id="{gid}" x1="0" y1="0" x2="{x2}" y2="{y2}">'
          f'<stop stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>')


def tile(top, bottom, glyph):
  """A glass app tile: gradient body, top sheen, lit rim and a soft floor shadow."""
  return (HEAD + "<defs>" + gradient("body", top, bottom)
          + '<linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".34"/>'
            '<stop offset=".22" stop-color="#fff" stop-opacity=".1"/><stop offset=".6" stop-color="#fff" stop-opacity="0"/></linearGradient>'
          + '<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".7"/>'
            '<stop offset=".35" stop-color="#fff" stop-opacity=".12"/><stop offset="1" stop-color="#fff" stop-opacity=".28"/></linearGradient>'
          + '<filter id="floor" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="1.6"/></filter>'
          + "</defs>"
          + '<rect x="6" y="8" width="52" height="52" rx="13" fill="#000" opacity=".35" filter="url(#floor)"/>'
          + '<rect x="4" y="4" width="56" height="56" rx="13.5" fill="url(#body)"/>'
          + glyph
          + '<rect x="4" y="4" width="56" height="56" rx="13.5" fill="url(#sheen)"/>'
          + '<rect x="4.5" y="4.5" width="55" height="55" rx="13" fill="none" stroke="url(#rim)" stroke-width="1"/>'
          + "</svg>")


FOLDER_GLYPHS = {
  "folder": "",
  "folder-documents": '<path d="M27 33h10l3 3v9H27z" fill="none" stroke-width="2" stroke-linejoin="round"/><path d="M30 39h7M30 42h5" stroke-width="1.6" stroke-linecap="round"/>',
  "folder-downloads": '<path d="M32 32v11M27 38.5l5 5 5-5" fill="none" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
  "folder-music": '<path d="M30 44V34l8-2v10" fill="none" stroke-width="2" stroke-linejoin="round"/><circle cx="28" cy="44" r="2.4"/><circle cx="36" cy="42" r="2.4"/>',
  "folder-pictures": '<rect x="25" y="32" width="14" height="12" rx="2" fill="none" stroke-width="2"/><path d="M26.5 42.5l4-4.5 3 3 2-2 2.5 3.5z" stroke="none"/>',
  "folder-videos": '<path d="M29 33.5v10l8.5-5z" stroke-linejoin="round" stroke-width="1.5"/>',
  "folder-projects": '<path d="M28.5 34.5L25 38.5l3.5 4M35.5 34.5l3.5 4-3.5 4M33.2 33.5l-2.4 10" fill="none" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
  "folder-home": '<path d="M25.5 39L32 33.5 38.5 39M27.5 37.5V44h9v-6.5" fill="none" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
}


def folder(glyph):
  """A blue folder: tabbed back panel, lighter front, sheen and an embossed glyph."""
  return (HEAD + "<defs>"
          + gradient("back", "#3F8EF2", "#2464CF", "0", "1")
          + gradient("front", "#86C6FF", "#4596F2", "0", "1")
          + '<linearGradient id="gloss" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".45"/><stop offset=".3" stop-color="#fff" stop-opacity="0"/></linearGradient>'
          + '<filter id="floor" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="1.4"/></filter>'
          + "</defs>"
          + '<rect x="7" y="16" width="50" height="40" rx="6" fill="#000" opacity=".3" filter="url(#floor)"/>'
          + '<path d="M6 16a4 4 0 0 1 4-4h12.5a4 4 0 0 1 3.2 1.6L28 17h26a4 4 0 0 1 4 4v29a4 4 0 0 1-4 4H10a4 4 0 0 1-4-4z" fill="url(#back)"/>'
          + '<rect x="6" y="22" width="52" height="32" rx="4.5" fill="url(#front)"/>'
          + '<rect x="6" y="22" width="52" height="32" rx="4.5" fill="url(#gloss)"/>'
          + '<rect x="6.5" y="22.5" width="51" height="31" rx="4" fill="none" stroke="#fff" stroke-opacity=".45" stroke-width="1"/>'
          + (f'<g fill="#1E5BB5" stroke="#1E5BB5" fill-opacity=".62" stroke-opacity=".62">{glyph}</g>' if glyph else "")
          + "</svg>")


FILE_GLYPHS = {
  "file": "",
  "file-text": '<path d="M22 32h20M22 37h20M22 42h14" stroke="#8D939D" stroke-width="2.2" stroke-linecap="round"/>',
  "file-image": '<circle cx="38" cy="32" r="3.2" fill="#FFB547"/><path d="M20 47l8-10 5 6 4-4 7 8z" fill="#34B36A"/>',
  "file-audio": '<path d="M29 46V34l11-2.5v12" fill="none" stroke="#F0508A" stroke-width="2.4" stroke-linejoin="round"/><circle cx="26.5" cy="46" r="3" fill="#F0508A"/><circle cx="37.5" cy="43.5" r="3" fill="#F0508A"/>',
  "file-video": '<rect x="20" y="31" width="24" height="17" rx="3.5" fill="#7D5CF0"/><path d="M29.5 35.5v8l6.5-4z" fill="#fff"/>',
  "file-code": '<path d="M27 33l-6 6 6 6M37 33l6 6-6 6M33.5 31.5l-3 15" fill="none" stroke="#5B6CF0" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
  "file-archive": '<rect x="29" y="12" width="6" height="28" fill="#B98A5E"/><path d="M29 15h3M32 19h3M29 23h3M32 27h3M29 31h3M32 35h3" stroke="#7A5634" stroke-width="2"/><rect x="28" y="39" width="8" height="8" rx="2" fill="#7A5634"/>',
  "file-pdf": '<rect x="18" y="35" width="28" height="11" rx="3" fill="#EF4B4B"/><path d="M22 40.5h20" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/><path d="M22 30h20" stroke="#C3C8D0" stroke-width="2.2" stroke-linecap="round"/>',
}


def paper(glyph):
  """A sheet with a folded corner, a soft shadow and a coloured type glyph."""
  return (HEAD + "<defs>"
          + gradient("sheet", "#FFFFFF", "#E3E6EB", "0", "1")
          + gradient("fold", "#F4F6F8", "#BFC5CE", "1", "1")
          + '<filter id="floor" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="1.3"/></filter>'
          + "</defs>"
          + '<path d="M15 8h24l12 12v36H15z" fill="#000" opacity=".28" filter="url(#floor)" transform="translate(0 1.5)"/>'
          + '<path d="M17 5h23l12 12v39a3 3 0 0 1-3 3H17a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3z" fill="url(#sheet)"/>'
          + '<path d="M40 5v9a3 3 0 0 0 3 3h9z" fill="url(#fold)"/>'
          + '<path d="M17 5.5h22.8l11.7 11.7V56a2.5 2.5 0 0 1-2.5 2.5H17a2.5 2.5 0 0 1-2.5-2.5V8A2.5 2.5 0 0 1 17 5.5z" fill="none" stroke="#000" stroke-opacity=".12"/>'
          + glyph + "</svg>")


APPS = {
  "everest-files": ("#5DB2FF", "#1C5ED4",
    '<path d="M17 24a3 3 0 0 1 3-3h7.5l3 3H44a3 3 0 0 1 3 3v15a3 3 0 0 1-3 3H20a3 3 0 0 1-3-3z" fill="#fff"/>'
    '<path d="M22 41l6.5-8 4 4.5 3-3 6.5 6.5z" fill="#2C74E0"/>'),
  "everest-terminal": ("#474A52", "#141519",
    '<path d="M18 23l9 8-9 8" fill="none" stroke="#F4F5F7" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/>'
    '<rect x="30" y="38" width="15" height="3.6" rx="1.8" fill="#FF8F70"/>'),
  "everest-browser": ("#6FE6D2", "#1477C2",
    '<g fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round">'
    '<circle cx="32" cy="32" r="14.5"/><ellipse cx="32" cy="32" rx="6.4" ry="14.5"/><path d="M18.4 27h27.2M18.4 37h27.2"/></g>'),
  "everest-agent": ("#C3A6FF", "#6338DB",
    '<path d="M30 16.5c1.7 9.3 4.2 11.8 13.5 13.5-9.3 1.7-11.8 4.2-13.5 13.5-1.7-9.3-4.2-11.8-13.5-13.5 9.3-1.7 11.8-4.2 13.5-13.5z" fill="#fff"/>'
    '<path d="M43.5 37.5c.8 4.3 1.9 5.4 6.2 6.2-4.3.8-5.4 1.9-6.2 6.2-.8-4.3-1.9-5.4-6.2-6.2 4.3-.8 5.4-1.9 6.2-6.2z" fill="#fff" fill-opacity=".85"/>'),
  "everest-calculator": ("#FFB067", "#EE4D6A",
    '<rect x="17" y="17" width="13" height="13" rx="3.5" fill="#fff" fill-opacity=".92"/><rect x="34" y="17" width="13" height="13" rx="3.5" fill="#fff" fill-opacity=".92"/>'
    '<rect x="17" y="34" width="13" height="13" rx="3.5" fill="#fff" fill-opacity=".92"/><rect x="34" y="34" width="13" height="13" rx="3.5" fill="#fff"/>'
    '<path d="M20 23.5h7M23.5 20v7M37 23.5h7M20.5 37.5l6 6M26.5 37.5l-6 6M37 39h7M37 42.5h7" stroke="#E2586A" stroke-width="2" stroke-linecap="round"/>'),
  "everest-notes": ("#FFE38E", "#F4A93A",
    '<rect x="18" y="14" width="28" height="36" rx="4" fill="#fff"/>'
    '<path d="M23 23h18M23 29h18M23 35h18M23 41h11" stroke="#E7B24C" stroke-width="2.2" stroke-linecap="round"/>'),
  "everest-settings": ("#A3ABB6", "#4A515B",
    '<circle cx="32" cy="32" r="12.5" fill="none" stroke="#F4F5F7" stroke-width="5.5" stroke-dasharray="4.4 2.15"/>'
    '<circle cx="32" cy="32" r="9" fill="#F4F5F7"/><circle cx="32" cy="32" r="3.8" fill="#6B737E"/>'),
}

TRASH = (HEAD + "<defs>" + gradient("bin", "#F2F4F7", "#AEB4BE", "0", "1")
         + '<filter id="floor" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="1.4"/></filter></defs>'
         + '<path d="M17 18h30l-3 38H20z" fill="#000" opacity=".3" filter="url(#floor)" transform="translate(0 2)"/>'
         + '<path d="M16 17h32l-3.2 37.5a3 3 0 0 1-3 2.5H22.2a3 3 0 0 1-3-2.5z" fill="url(#bin)" fill-opacity=".92"/>'
         + '<path d="M25 22l1 30M32 22v30M39 22l-1 30" stroke="#8A919C" stroke-width="2" stroke-linecap="round" stroke-opacity=".7"/>'
         + '<rect x="13" y="11" width="38" height="7" rx="3.5" fill="#E9ECF0" stroke="#000" stroke-opacity=".1"/>'
         + '<path d="M16.5 17.5h31" stroke="#fff" stroke-opacity=".9"/></svg>')


def main(target):
  out = Path(target)
  for name, (top, bottom, glyph) in APPS.items():
    (out / f"{name}.svg").write_text(tile(top, bottom, glyph) + "\n")
  for name, glyph in FOLDER_GLYPHS.items():
    (out / f"everest-{name}.svg").write_text(folder(glyph) + "\n")
  for name, glyph in FILE_GLYPHS.items():
    (out / f"everest-{name}.svg").write_text(paper(glyph) + "\n")
  (out / "everest-trash.svg").write_text(TRASH + "\n")


if __name__ == "__main__":
  main(sys.argv[1])
