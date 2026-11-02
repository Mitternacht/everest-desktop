#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
output=${1:-$source_dir/macos-gesture-probe.so}

version=$(pkg-config --modversion hyprland)
if [[ $version != "0.56.2" && $version != "0.57.0" ]]; then
  printf 'Gesture probe requires the selected Hyprland 0.56.2 or 0.57.0 development headers.\n' >&2
  exit 1
fi

read -r -a compiler_flags <<<"$(pkg-config --cflags hyprland lua)"
read -r -a linker_flags <<<"$(pkg-config --libs hyprland lua)"
c++ -std=c++23 -O2 -fPIC -shared -fno-gnu-unique \
  "${compiler_flags[@]}" "$source_dir/main.cpp" \
  "${linker_flags[@]}" -o "$output"
printf '%s\n' "$output"
