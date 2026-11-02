#!/bin/bash
source "$(dirname "$0")/base-test.sh"

if [[ ${QT_QPA_PLATFORM:-} != "offscreen" ]]; then
  require_compositor "Button hover geometry runtime test"
fi

if ! command -v quickshell >/dev/null 2>&1; then
  skip "quickshell not installed; skipping Button hover geometry runtime test"
  exit 0
fi

TMPDIR=$(mktemp -d)
cleanup() {
  if [[ -d $TMPDIR ]]; then
    rm -rf "$TMPDIR"
  fi
}
trap cleanup EXIT

ln -s "$ROOT/shell/Ui" "$TMPDIR/Ui"
ln -s "$ROOT/shell/Commons" "$TMPDIR/Commons"

cat >"$TMPDIR/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

ShellRoot {
  id: root

  function fail(message) {
    console.log("RESULT fail " + message)
    Qt.quit()
  }

  function checkStable(button, width, height, label, next) {
    Qt.callLater(function() {
      if (button.implicitWidth !== width || button.implicitHeight !== height) {
        root.fail(label + " changed from " + width + "x" + height + " to " + button.implicitWidth + "x" + button.implicitHeight)
        return
      }
      next()
    })
  }

  function runChecks() {
    var plainWidth = plainButton.implicitWidth
    var plainHeight = plainButton.implicitHeight
    plainButton.hasCursor = true
    checkStable(plainButton, plainWidth, plainHeight, "hover-cursor", function() {
      plainButton.hasCursor = false
      plainButton.selected = true
      checkStable(plainButton, plainWidth, plainHeight, "selected", function() {
        var focusWidth = focusableButton.implicitWidth
        var focusHeight = focusableButton.implicitHeight
        focusableButton.hasCursor = true
        checkStable(focusableButton, focusWidth, focusHeight, "focusable hover-cursor", function() {
          checkSelectedWidth(0)
        })
      })
    })
  }

  function checkSelectedWidth(index) {
    var buttons = [proportionalButton, monospaceButton]
    if (index === buttons.length) {
      console.log("RESULT pass")
      Qt.quit()
      return
    }
    var button = buttons[index]
    var width = button.implicitWidth
    var height = button.implicitHeight
    button.selected = true
    checkStable(button, width, height, button.fontFamily + " selected", function() {
      button.selected = false
      checkStable(button, width, height, button.fontFamily + " deselected", function() {
        root.checkSelectedWidth(index + 1)
      })
    })
  }

  Component.onCompleted: {
    Style.styleOverrides = ({
      "hover-cursor-border-width": 3,
      "selected-border-width": 5,
      "focus-border-width": 7
    })
    Qt.callLater(runChecks)
  }

  Item {
    Button {
      id: plainButton
      text: "Refresh"
    }

    Button {
      id: focusableButton
      text: "Save"
      focusable: true
    }

    Button {
      id: proportionalButton
      text: "Refresh"
      fontFamily: "Sans"
    }

    Button {
      id: monospaceButton
      text: "Refresh"
      fontFamily: "monospace"
    }
  }
}
QML

output=$(timeout 15 quickshell -p "$TMPDIR" --no-color 2>&1) || {
  printf '%s\n' "$output" >&2
  fail "Button hover geometry runtime fixture exits cleanly"
}

if ! grep -q "RESULT pass" <<<"$output"; then
  printf '%s\n' "$output" >&2
  fail "Button implicit geometry is stable across hover/selected states"
fi

pass "Button implicit geometry is stable across hover/selected states"
