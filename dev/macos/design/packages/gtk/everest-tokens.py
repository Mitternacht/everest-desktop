#!/usr/bin/python3
"""Apply the first-party alpine toolkit palette/geometry to pinned GTK sources."""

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
  "base_color": "if($variant == 'light', #F4F6F7, #14191F)",
  "text_color": "if($variant == 'light', #26323F, #E8EDF1)",
  "bg_color": "if($variant == 'light', #E4EAEE, #1B222A)",
  "backdrop_color": "if($variant == 'light', #DEE7EC, #171D24)",
  "fg_color": "if($variant == 'light', #26323F, #E8EDF1)",
  "alt_fg_color": "if($variant == 'light', #52636F, #BBC6CF)",
  "hint_fg_color": "if($variant == 'light', #596874, #99A6B1)",
  "selected_fg_color": "if($variant == 'light', #F4F6F7, #13212D)",
  "selected_bg_color": "if($variant == 'light', #245F7F, #93BCD0)",
  "header_bg": "if($variant == 'light', #E9EFF2, #1E2630)",
  "header_highlight": "if($variant == 'light', #F4F6F7, #2E3B47)",
  "header_fg": "if($variant == 'light', #26323F, #E8EDF1)",
})
replace_variables(Path("src/sass/_colors-palette.scss"), {
  "theme_color_default": "#93BCD0",
  "theme_color_blue": "#83B6D0",
  "theme_color_red": "#CD847D",
  "theme_color_green": "#91B49A",
  "theme_color_orange": "#C89D80",
  "theme_color_yellow": "#CCB48E",
})
replace_variables(Path("src/sass/_variables.scss"), {
  "font-family": '"sans-serif"',
  "large-font-family": '"sans-serif"',
  "headerbar_size": "44px",
  "bt_radius": "8px",
  "wm_radius": "12px",
  "mn_radius": "10px",
  "po_radius": "16px",
  "modal_radius": "18px",
})
