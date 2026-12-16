#!/usr/bin/env python3
"""Inline Hyprland's #include shaders for finishbench.

  finish-expand.py GLSL_DIR ACRYLICFINISH.frag OUT_DIR

GLSL_DIR is Hyprland's src/render/shaders/glsl (the includes and the blur
shaders), ACRYLICFINISH.frag the finish shader under test. Writes into OUT_DIR:
finish-cm0.frag and finish-cm1.frag (the two variants the compositor builds),
blur1.frag, blur2.frag and tex300.vert. defines.h is generated the way
CShaderLoader::getDefines does it.
"""
import re
import shutil
import sys
from pathlib import Path

glsl = Path(sys.argv[1])
finish = Path(sys.argv[2])
out = Path(sys.argv[3])

FEATURES = [
    "USE_RGBA", "USE_DISCARD", "USE_TINT", "USE_ROUNDING", "USE_CM", "USE_TONEMAP", "USE_SDR_MOD", "USE_BLUR", "USE_ICC", "USE_MIRROR",
    "USE_MOTION_BLUR", "USE_BLUR_ALPHA_MASK", "USE_BLUR_MATTE", "USE_ALT_TONEMAP", "USE_BLUR_PROPORTIONAL",
]


def defines(enabled):
    lines = [f"#define {name} {1 if name in enabled else 0}" for name in FEATURES]
    lines += ["#define SOURCE_TF 9", "#define TARGET_TF 9"]
    return "\n".join(lines) + "\n"


def expand(path, enabled, seen):
    lines = []
    for line in path.read_text().splitlines():
        match = re.match(r'\s*#include\s+"([^"]+)"', line)
        if match:
            name = match.group(1)
            if name == "defines.h":
                if name not in seen:
                    seen.add(name)
                    lines.append(defines(enabled))
            else:
                lines.append(expand(glsl / name, enabled, seen))
            continue
        if "GL_ARB_shading_language_include" in line:
            continue
        lines.append(line)
    return "\n".join(lines)


out.mkdir(parents=True, exist_ok=True)
(out / "finish-cm0.frag").write_text(expand(finish, set(), set()) + "\n")
(out / "finish-cm1.frag").write_text(expand(finish, {"USE_CM"}, set()) + "\n")
(out / "blur1.frag").write_text(expand(glsl / "blur1.frag", set(), set()) + "\n")
(out / "blur2.frag").write_text(expand(glsl / "blur2.frag", set(), set()) + "\n")
shutil.copyfile(glsl / "tex300.vert", out / "tex300.vert")
