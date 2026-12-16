// Draw the staged SDDM theme with stand-in greeter objects and save a picture,
// without a greeter, a compositor window or any account:
//
//   QT_QPA_PLATFORM=offscreen qml6 preview-greeter.qml -- THEME_DIR OUT.png [menu|failed]
import QtQuick

Item {
  id: harness

  readonly property var options: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)

  width: 1600
  height: 900

  QtObject {
    id: sddm
    property bool canSuspend: true
    property bool canReboot: true
    property bool canPowerOff: true
    signal loginFailed()
    signal loginSucceeded()
    function login(user, password, session) { console.log("login", user, session) }
    function suspend() {}
    function reboot() {}
    function powerOff() {}
  }

  QtObject {
    id: keyboard
    property bool capsLock: false
  }

  ListModel {
    id: userModel
    property int lastIndex: 0
    ListElement { name: "alex"; realName: "Alex Summit"; icon: "" }
    ListElement { name: "everest-preview"; realName: ""; icon: "" }
  }

  ListModel {
    id: sessionModel
    property int lastIndex: 0
    ListElement { name: "Everest" }
    ListElement { name: "Omarchy (Hyprland uwsm)" }
    ListElement { name: "Hyprland" }
  }

  Loader {
    id: theme
    anchors.fill: parent
    source: "file://" + harness.options[0] + "/Main.qml"
    onStatusChanged: {
      if (status === Loader.Error) Qt.exit(1)
    }
    onLoaded: {
      item.width = Qt.binding(() => harness.width)
      item.height = Qt.binding(() => harness.height)
      if (harness.options[2] === "menu") item.sessionMenuOpen = true
      if (harness.options[2] === "failed") sddm.loginFailed()
    }
  }

  // Images and the canvases that draw them settle over a few frames.
  Timer {
    interval: 1500
    running: true
    onTriggered: theme.grabToImage(function(result) {
      Qt.exit(result.saveToFile(harness.options[1]) ? 0 : 1)
    })
  }
}
