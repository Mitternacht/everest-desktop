#!/usr/bin/python3
"""Apply the first-party Everest Summit palette/geometry to pinned GTK sources."""

from pathlib import Path
import re


def replace_variables(path, variables):
  text = path.read_text()
  for name, value in variables.items():
    text, count = re.subn(r"(?m)^\$" + re.escape(name) + r":[^\n]*;[^\n]*$", f"${name}: {value};", text, count=1)
    if count != 1:
      raise RuntimeError(f"pinned upstream variable missing: {path}: ${name}")
  path.write_text(text)


replace_variables(Path("src/sass/_colors.scss"), {
  "base_color": "if($variant == 'light', #F4F6F7, #101113)",
  "text_color": "if($variant == 'light', #26323F, #ECEDEF)",
  "bg_color": "if($variant == 'light', #E4EAEE, #141518)",
  "backdrop_color": "if($variant == 'light', #DEE7EC, #121316)",
  "fg_color": "if($variant == 'light', #26323F, #ECEDEF)",
  "alt_fg_color": "if($variant == 'light', #52636F, #A1A3A8)",
  "hint_fg_color": "if($variant == 'light', #596874, #8E9096)",
  "selected_fg_color": "if($variant == 'light', #F4F6F7, #FFFFFF)",
  "selected_bg_color": "if($variant == 'light', #1F6FD1, #2E7BD6)",
  "header_bg": "if($variant == 'light', #E9EFF2, #17181B)",
  "header_highlight": "if($variant == 'light', #F4F6F7, #24252A)",
  "header_fg": "if($variant == 'light', #26323F, #ECEDEF)",
})
replace_variables(Path("src/sass/_colors-palette.scss"), {
  "theme_color_default": "#4A9BF0",
  "theme_color_blue": "#4A9BF0",
  "theme_color_red": "#FF6B6B",
  "theme_color_green": "#5FD18B",
  "theme_color_orange": "#FF8F70",
  "theme_color_yellow": "#F5C06B",
})
replace_variables(Path("src/sass/_variables.scss"), {
  "font-family": '"Adwaita Sans", sans-serif',
  "large-font-family": '"Adwaita Sans", sans-serif',
  "headerbar_size": "44px",
  "bt_radius": "8px",
  "wm_radius": "12px",
  "mn_radius": "10px",
  "po_radius": "16px",
  "modal_radius": "18px",
})
