#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

if ! command -v quickshell >/dev/null 2>&1 || [[ -z ${WAYLAND_DISPLAY:-} ]]; then
  skip "quickshell or a Wayland session not available; skipping Dock folder tests"
  exit 0
fi

run_qml_fixture dock-folders "the Dock follows its Trash and reads Downloads only while open" Commons plugins
