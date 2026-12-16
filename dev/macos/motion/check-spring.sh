#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
temporary=$(mktemp -d)
trap 'rm -rf -- "$temporary"' EXIT

if (( $# == 1 )); then
  # Optional unpacked exact hyprutils source tree; does not install anything.
  c++ -std=c++23 -O2 -I "$1/include" \
    "$source_dir/spring-check.cpp" "$1/src/animation/Spring.cpp" -o "$temporary/check"
else
  if [[ $(pkg-config --modversion hyprutils) != "0.14.3" ]]; then
    printf 'Use the selected hyprutils 0.14.3 headers/runtime, or pass its unpacked source tree.\n' >&2
    exit 1
  fi
  read -r -a compiler_flags <<<"$(pkg-config --cflags hyprutils)"
  read -r -a linker_flags <<<"$(pkg-config --libs hyprutils)"
  c++ -std=c++23 -O2 "${compiler_flags[@]}" "$source_dir/spring-check.cpp" \
    "${linker_flags[@]}" -o "$temporary/check"
fi
"$temporary/check"
