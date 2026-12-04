#!/usr/bin/env python3
"""Inline Hyprland's #include shaders for a GLES bench (CM off, sRGB)."""
import re, sys
from pathlib import Path
src = Path(sys.argv[1]); out = Path(sys.argv[2])
DEFINES = """#define USE_RGBA 1
#define USE_DISCARD 0
#define USE_TINT 0
#define USE_ROUNDING 0
#define USE_CM 0
#define USE_TONEMAP 0
#define USE_ALT_TONEMAP 0
#define USE_SDR_MOD 0
#define USE_BLUR 0
#define USE_ICC 0
#define USE_MIRROR 0
#define USE_BLUR_MATTE 0
#define SOURCE_TF 9
#define TARGET_TF 9
"""
def expand(name, seen):
    if name == "defines.h":
        if name in seen: return ""
        seen.add(name); return DEFINES
    lines = []
    for line in (src / name).read_text().splitlines():
        m = re.match(r'\s*#include\s+"([^"]+)"', line)
        if m: lines.append(expand(m.group(1), seen)); continue
        if "GL_ARB_shading_language_include" in line: continue
        lines.append(line)
    return "\n".join(lines)
for name, dst in [("blurprepare.frag","cur_prepare.frag"),("blur1.frag","cur_blur1.frag"),("blur2.frag","cur_blur2.frag"),("acrylicfinish.frag","cur_finish.frag")]:
    text = expand(name, set())
    (out / dst).write_text(text)
