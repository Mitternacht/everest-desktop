#!/bin/bash
set -euo pipefail
recipe_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source_dir=${1:?Usage: test-layer-material-shape.sh /path/to/prepared/hyprland-source}
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
"${CXX:-c++}" -std=c++23 -Wall -Wextra -Werror -I "$source_dir/src/render" "$recipe_dir/tests/layer-material-shape.cpp" -o "$stage/layer-material-shape-test"
"$stage/layer-material-shape-test"
