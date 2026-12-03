import QtQuick
import Quickshell
import Quickshell.Wayland

// One screen of the splash, laid out as the Omarchy Plymouth theme laid it
// out: the logo centred, the unlock field 40px under it with the lock to its
// left, and the progress bar where the field was. Clicking the eye inside the
// field's right edge (or pressing Tab) toggles showing the password instead of
// dots, and the keyboard in the bottom-right corner (or Shift+Tab) switches
// the layout it is typed in. The boot splash (shell.qml) and the login screen
// (greeter.qml) both draw it, each as its `shell`, which all its screens share:
// `phase`, `progress`, `colors`, `password` (Password.qml), `layouts`
// (Layouts.qml), `submit()`, `dismiss()` and `showPointer()`, and the boot
// splash's `message` too. `appearance` names an Appearance directory, which
// puts a wallpaper and a card behind all of it, and the login screen's
// `sessionCount`, `sessionName` and `nextSession(step)` add a session picker
// (a click, or Up and Down).
PanelWindow {
  id: window

  required property var shell
  readonly property var colors: look.active ? look.colors : shell.colors
  readonly property Password password: shell.password
  readonly property Layouts layouts: shell.layouts

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
  WlrLayershell.namespace: "omarchy-splash"
  color: colors.background

  Appearance {
    id: look
    directory: window.shell.appearance ?? ""
  }

  // The login screen names who is signing in; the boot splash does not know.
  readonly property string user: shell.user ?? ""
  readonly property bool pickingSession: field.visible && (shell.sessionCount ?? 0) > 1
  // The card's dark field, which the eye and the lock are cut out of.
  readonly property color well: look.active ? "#10141b" : colors.background

  // The one font the boot image carries (etc/initcpio/install/omarchy-splash),
  // at the same path in the real root for the login screen.
  FontLoader {
    id: mono
    source: "file:///usr/share/fonts/noto/NotoSansMono-Regular.ttf"
  }

  // No cursor over the splash, as over Plymouth's, until the pointer moves
  // while the field is up, for the eye. The compositor hides it again once it
  // rests or a key is typed (shell.qml, greeter.lua). A compositor entering
  // the window under a pointer that stays put doesn't count as a move, nor
  // does one from before the field last came up.
  MouseArea {
    id: pointer

    property point last: Qt.point(NaN, NaN)
    property bool moved: false

    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    hoverEnabled: true
    cursorShape: field.visible && moved ? Qt.ArrowCursor : Qt.BlankCursor
    onPositionChanged: mouse => {
      if (field.visible && !isNaN(last.x) && (mouse.x !== last.x || mouse.y !== last.y)) moved = true
      last = Qt.point(mouse.x, mouse.y)
    }
    onMovedChanged: if (moved) window.shell.showPointer()
  }

  function reveal(shown, held) {
    password.revealHeld = !!held && shown && field.visible
    password.revealed = shown && field.visible
  }

  Image {
    anchors.fill: parent
    visible: look.active
    source: look.picture("wallpaper.png")
    fillMode: Image.PreserveAspectCrop
  }

  Card {
    visible: look.active
    width: Math.min(440, parent.width - 32)
    height: field.y + field.height + 44 - y
    x: Math.round((parent.width - width) / 2)
    y: Math.round(logo.y - 28)
    picture: look.picture("wallpaper-blur.png")
    screen: Qt.size(parent.width, parent.height)
  }

  // In the logo's place on the card: the user's picture and name at the login
  // screen, the mark and its name at boot.
  Item {
    visible: look.active
    anchors.fill: logo

    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 6
      spacing: 18

      Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 118
        height: 118

        Rectangle {
          anchors.fill: parent
          radius: width / 2
          visible: window.user !== "" && face.status !== Image.Ready
          color: "#344658"
          border.width: 1
          border.color: Qt.rgba(0.85, 0.92, 0.95, 0.35)

          Text {
            anchors.centerIn: parent
            text: window.user.charAt(0).toUpperCase()
            textFormat: Text.PlainText
            font.family: "Adwaita Sans"
            font.pixelSize: 50
            color: window.colors.foreground
          }
        }

        // Staging crops the picture round, as no shader can here.
        Image {
          id: face
          anchors.fill: parent
          visible: window.user !== ""
          source: window.user !== "" ? look.picture("face.png") : ""
        }

        Image {
          anchors.fill: parent
          visible: window.user === ""
          source: look.picture("mark.png")
          fillMode: Image.PreserveAspectFit
        }
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: window.user !== ""
        text: window.user
        textFormat: Text.PlainText
        font.family: "Adwaita Sans"
        font.pixelSize: 24
        font.weight: Font.DemiBold
        color: window.colors.foreground
      }

      // A picture, since the boot image carries no proportional font.
      Image {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: window.user === ""
        source: look.picture("wordmark.png")
        width: 168
        height: 40
      }
    }
  }

  // The login screen's signature, where the card shows the user instead.
  Row {
    visible: look.active && window.user !== ""
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.margins: 32
    spacing: 10

    Image {
      width: 32
      height: 32
      source: look.picture("mark.png")
    }

    Image {
      anchors.verticalCenter: parent.verticalCenter
      width: 101
      height: 24
      source: look.picture("wordmark.png")
    }
  }

  Logo {
    id: logo
    visible: !look.active
    anchors.centerIn: parent
    // Narrower than the logo on a portrait screen at scale 2.
    width: Math.min(810, parent.width - 80)
    height: width * 19 / 81
    color: window.colors.accent
  }

  Item {
    id: field
    visible: window.shell.phase === "password"
    onVisibleChanged: if (!visible) {
      pointer.moved = false
      window.reveal(false)
    }
    width: 286
    height: 48
    x: (parent.width - width) / 2
    y: logo.y + logo.height + 40

    readonly property color color: window.password.failed ? window.colors.error : window.colors.foreground
    // Where the dots or the shown password stop, 8px before the eye.
    readonly property real contentEnd: width - eye.anchors.rightMargin - eye.width - 8

    Lock {
      // Off balance on a centred card, whose pill field says enough.
      visible: !look.active
      anchors.right: parent.left
      anchors.rightMargin: 15
      anchors.verticalCenter: parent.verticalCenter
      height: parent.height * 0.8
      color: field.color
      cutout: window.colors.background
    }

    Rectangle {
      anchors.fill: parent
      radius: look.active ? height / 2 : 0
      color: look.active ? window.well : Qt.rgba(0, 0, 0, 0.05)
      border.width: 2
      border.color: look.active && !window.password.failed ? window.colors.accent : field.color
    }

    Eye {
      id: eye
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      height: 14
      color: field.color
      // The field's own shade, over which it is drawn.
      cutout: look.active ? window.well : Qt.tint(window.colors.background, Qt.rgba(0, 0, 0, 0.05))
      crossed: !window.password.revealed

      MouseArea {
        anchors.fill: parent
        anchors.margins: -8
        onClicked: window.reveal(!window.password.revealed)
      }
    }

    // The shown password, each character over its dot (Noto Sans Mono at 20px
    // advances 12px, the dots' pitch), its end in view once it outgrows them.
    Item {
      x: 18
      width: field.contentEnd - x
      height: parent.height
      clip: true
      visible: window.password.revealed

      Text {
        id: shown
        x: Math.min(0, parent.width - width)
        anchors.verticalCenter: parent.verticalCenter
        text: window.password.text
        textFormat: Text.PlainText
        font.family: mono.name
        font.pixelSize: 20
        color: window.colors.foreground
      }
    }

    Repeater {
      // As many as fit, the first ending 27px in (none while the field is
      // still being laid out).
      model: window.password.revealed ? 0 : Math.max(0, Math.min(Math.floor((field.contentEnd - 27) / 12) + 1, [...window.password.text].length))

      Rectangle {
        required property int index
        x: 20 + index * 12
        y: (field.height - height) / 2
        width: 7
        height: 7
        radius: 3.5
        color: window.colors.foreground
      }
    }
  }

  // The layout the password is typed in, while there is another to switch to,
  // which a click, tap or Shift+Tab does.
  Item {
    id: layoutIndicator
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 32
    width: toggle.width
    height: toggle.height
    visible: field.visible && window.layouts.count > 1

    property color tint: window.colors.foreground

    ColorAnimation {
      id: layoutFlash
      target: layoutIndicator
      property: "tint"
      from: window.colors.accent
      to: window.colors.foreground
      duration: 450
      easing.type: Easing.OutQuad
    }

    Connections {
      target: window.layouts
      function onIndexChanged() {
        if (field.visible) layoutFlash.restart()
      }
    }

    Row {
      id: toggle
      spacing: 10

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: window.layouts.label
        textFormat: Text.PlainText
        font.family: mono.name
        font.pixelSize: 16
        color: layoutIndicator.tint
      }

      Keyboard {
        anchors.verticalCenter: parent.verticalCenter
        height: 14
        color: layoutIndicator.tint
      }
    }

    MouseArea {
      anchors.fill: parent
      anchors.margins: -8
      onClicked: {
        window.layouts.next()
        window.password.touchReveal()
      }
    }
  }

  Rectangle {
    visible: window.shell.phase === "progress"
    width: 300
    height: look.active ? 4 : 10
    radius: look.active ? 2 : 0
    x: (parent.width - width) / 2
    y: field.y + (field.height - height) / 2
    color: look.active ? Qt.alpha(window.colors.foreground, 0.2) : Qt.tint(window.colors.background, Qt.alpha(window.colors.foreground, 0.1))

    Rectangle {
      radius: parent.radius
      width: Math.max(1, Math.round(parent.width * window.shell.progress))
      height: parent.height
      color: window.colors.foreground
    }
  }

  // Which session the password signs in to, where there is more than one.
  Rectangle {
    visible: window.pickingSession
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 28
    width: sessionLabel.implicitWidth + 44
    height: 40
    radius: look.active ? height / 2 : 0
    color: look.active ? Qt.rgba(0.05, 0.07, 0.1, 0.6) : "transparent"
    border.width: 1
    border.color: Qt.alpha(window.colors.foreground, 0.3)

    Text {
      id: sessionLabel
      anchors.centerIn: parent
      text: "Session: " + (window.shell.sessionName ?? "") + "  \u2195"
      textFormat: Text.PlainText
      font.family: look.active ? "Adwaita Sans" : mono.name
      font.pixelSize: 15
      color: window.colors.foreground
    }

    MouseArea {
      anchors.fill: parent
      onClicked: window.shell.nextSession(1)
    }
  }

  // A boot hook's message, under the field or the bar.
  Text {
    x: (parent.width - width) / 2
    y: field.y + field.height + 24
    width: Math.min(implicitWidth, parent.width - 80)
    text: window.shell.message ?? ""
    textFormat: Text.PlainText
    elide: Text.ElideRight
    font.family: mono.name
    font.pixelSize: 16
    color: window.colors.foreground
  }

  // Keys arrive through an invisible TextInput rather than a plain Item
  // because Qt runs dead-key compose only for an item that takes an input
  // method; composed text lands in `text`. Every key event is handled here,
  // so the TextInput never edits on its own.
  TextInput {
    width: 1
    height: 1
    opacity: 0
    focus: true
    echoMode: TextInput.Password

    onTextChanged: {
      if (text === "") return
      window.password.append(text)
      text = ""
    }

    // Plymouth's line editing, but for Ctrl+C and Ctrl+D, which clear rather
    // than cancel the prompt (that dropped Plymouth's boot to the emergency
    // shell). Alt+F8 is the Windows sign-in screen's shortcut; Qt's key repeat
    // releases F8 too. Tab toggles visibility and Shift+Tab cycles layouts
    // when more than one is configured. Escape (or Ctrl+[) is the shell's to
    // handle.
    Keys.onReleased: event => {
      if (event.key === Qt.Key_F8 && !event.isAutoRepeat && window.password.revealHeld) {
        window.reveal(false)
      }
    }
    Keys.onPressed: event => {
      event.accepted = true
      const action = window.password.actionForKey(
        event.key, event.modifiers, event.text, event.isAutoRepeat,
        field.visible, window.layouts.count, window.shell.sessionCount ?? 0
      )
      if (action === "toggleReveal") {
        window.reveal(!window.password.revealed)
      } else if (action === "nextSession") {
        window.shell.nextSession(1)
      } else if (action === "previousSession") {
        window.shell.nextSession(-1)
      } else if (action === "nextLayout") {
        window.layouts.next()
        window.password.touchReveal()
      } else if (action === "reveal") {
        window.reveal(true, true)
      } else if (action === "dismiss") {
        window.shell.dismiss()
      } else if (action === "submit") {
        window.shell.submit()
      } else if (action === "removeLast") {
        window.password.removeLast()
      } else if (action === "clear") {
        window.password.clear()
      } else if (action === "append") {
        window.password.append(event.text)
      }
    }
  }
}
