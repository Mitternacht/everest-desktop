import QtQuick
import Quickshell
import Quickshell.Io

// An optional look for the boot splash and the login screen: a directory with
// a wallpaper behind a frosted card, a mark, and the colors that read on them.
// Without it, or without its colors file, both draw the theme's stock look.
//
//   colors              as SplashColors.qml reads them
//   wallpaper.png       behind everything
//   wallpaper-blur.png  the same picture blurred, for the card
//   mark.png            the emblem, with wordmark.png under it at boot
//   face.png            optional: the login screen's picture of the user
Scope {
  id: appearance

  required property string directory

  readonly property bool active: directory !== "" && String(marker.text()).trim() !== ""
  readonly property var colors: palette.colors

  function picture(name) {
    return active ? "file://" + directory + "/" + name : ""
  }

  FileView {
    id: marker
    path: appearance.directory === "" ? "" : appearance.directory + "/colors"
    blockLoading: true
    printErrors: false
  }

  SplashColors {
    id: palette
    path: marker.path
  }
}
