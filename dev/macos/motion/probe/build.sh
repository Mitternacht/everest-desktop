#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
output=${1:-$source_dir/everest-motion-probe.so}
if [[ $(pkg-config --modversion hyprland) != "0.57.0" ]]; then
  printf 'Motion probe requires the selected Hyprland 0.57.0 development headers.\n' >&2
  exit 1
fi
read -r -a compiler_flags <<<"$(pkg-config --cflags hyprland lua aquamarine)"
read -r -a linker_flags <<<"$(pkg-config --libs hyprland lua aquamarine)"
c++ -std=c++23 -O2 -fPIC -shared -fno-gnu-unique \
  "${compiler_flags[@]}" "$source_dir/main.cpp" \
  "${linker_flags[@]}" -o "$output"
printf '%s\n' "$output"
