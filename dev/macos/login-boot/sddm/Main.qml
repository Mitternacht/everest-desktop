import QtQuick

// Everest login screen: alpenglow ridges, a glass card with the person
// signing in, and pickers for the user and the session. The greeter provides
// sddm, userModel, sessionModel and keyboard; images are staged beside this
// file by dev/macos/install-login-boot.
Rectangle {
  id: root

  width: 1600
  height: 900
  color: "#0b1020"

  readonly property real s: Math.max(0.75, Math.min(2.0, height / 900))
  readonly property string fontFamily: "Adwaita Sans"
  readonly property color ink: "#e8edf1"
  readonly property color quiet: "#a9b5c1"
  readonly property color glacier: "#a8cedf"
  readonly property color copper: "#d3aa91"
  readonly property color rim: Qt.rgba(0.85, 0.92, 0.95, 0.22)

  property int userIndex: 0
  property int sessionIndex: 0
  property bool sessionMenuOpen: false
  property bool signingIn: false
  property bool failed: false
  property date now: new Date()

  readonly property int userCount: users.count
  readonly property var user: users.count > 0 ? users.itemAt(userIndex) : null
  readonly property var session: sessions.count > 0 ? sessions.itemAt(sessionIndex) : null
  readonly property bool capsLock: typeof keyboard !== "undefined" && keyboard !== null && keyboard.capsLock === true

  function clampIndex(index, count) {
    return count > 0 ? Math.max(0, Math.min(count - 1, index)) : 0
  }

  function selectUser(index) {
    if (userCount === 0) return
    userIndex = (index + userCount) % userCount
    failed = false
    password.text = ""
    password.forceActiveFocus()
  }

  function selectSession(index) {
    sessionIndex = clampIndex(index, sessions.count)
    sessionMenuOpen = false
    password.forceActiveFocus()
  }

  function submit() {
    if (signingIn || !user) return
    signingIn = true
    failed = false
    sddm.login(user.name, password.text, sessionIndex)
  }

  // The models expose their roles only to delegates, so keep one invisible
  // item per row to read the selected one from.
  Repeater {
    id: users
    model: userModel
    delegate: Item {
      property string name: model.name
      property string displayName: model.realName || model.name
      property string icon: model.icon || ""
    }
    onItemAdded: root.restoreSelection()
  }

  Repeater {
    id: sessions
    model: sessionModel
    delegate: Item {
      property string name: model.name
    }
    onItemAdded: root.restoreSelection()
  }

  property bool selectionRestored: false

  // Start on whoever signed in last, with the session they used.
  function restoreSelection() {
    if (selectionRestored) return
    userIndex = clampIndex(userModel.lastIndex, users.count)
    sessionIndex = clampIndex(sessionModel.lastIndex, sessions.count)
  }

  Component.onCompleted: {
    restoreSelection()
    selectionRestored = true
    password.forceActiveFocus()
  }

  Connections {
    target: sddm
    function onLoginFailed() {
      root.signingIn = false
      root.failed = true
      password.text = ""
      password.forceActiveFocus()
      shake.restart()
    }
    function onLoginSucceeded() {
      root.failed = false
    }
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: root.now = new Date()
  }

  Image {
    id: wallpaper
    anchors.fill: parent
    source: "background.png"
    fillMode: Image.PreserveAspectCrop
  }

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0.03, 0.05, 0.1, 0.14)
  }

  MouseArea {
    anchors.fill: parent
    onClicked: {
      root.sessionMenuOpen = false
      password.forceActiveFocus()
    }
  }

  // Frosted glass: the pre-blurred wallpaper, drawn where this surface sits,
  // under a tint and a rim. No shader is needed, so it also renders on a
  // greeter that falls back to software.
  component Glass: Item {
    id: glass

    property real radius: 20 * root.s
    property real tint: 0.5
    property real originX: x
    property real originY: y

    Canvas {
      id: frost
      anchors.fill: parent
      readonly property url picture: Qt.resolvedUrl("background-blur.jpg")

      Component.onCompleted: loadImage(picture)
      onImageLoaded: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      Connections {
        target: glass
        function onOriginXChanged() { frost.requestPaint() }
        function onOriginYChanged() { frost.requestPaint() }
      }

      onPaint: {
        var context = getContext("2d")
        context.reset()
        var r = Math.min(glass.radius, width / 2, height / 2)
        context.beginPath()
        context.roundedRect(0, 0, width, height, r, r)
        context.clip()
        if (isImageLoaded(picture) && blurProbe.status === Image.Ready) {
          var iw = blurProbe.sourceSize.width
          var ih = blurProbe.sourceSize.height
          var cover = Math.max(root.width / iw, root.height / ih)
          var left = (root.width - iw * cover) / 2
          var top = (root.height - ih * cover) / 2
          context.drawImage(picture, left - glass.originX, top - glass.originY, iw * cover, ih * cover)
        }
        context.fillStyle = Qt.rgba(0.082, 0.102, 0.129, glass.tint)
        context.fillRect(0, 0, width, height)
      }

      Image {
        id: blurProbe
        visible: false
        source: frost.picture
        onStatusChanged: frost.requestPaint()
      }
    }

    Rectangle {
      anchors.fill: parent
      radius: glass.radius
      color: "transparent"
      border.width: 1
      border.color: root.rim
    }
  }

  component Label: Text {
    color: root.ink
    font.family: root.fontFamily
    font.pixelSize: 14 * root.s
    textFormat: Text.PlainText
    renderType: Text.NativeRendering
  }

  // A round picture, or the person's initial when they never chose one: SDDM
  // reports its own placeholder face for those accounts.
  component Avatar: Item {
    id: avatar

    property string icon: ""
    property string displayName: ""
    readonly property bool hasPicture: icon !== "" && !/\/\.face\.icon$/.test(icon) && probe.status === Image.Ready

    Rectangle {
      anchors.fill: parent
      radius: width / 2
      visible: !avatar.hasPicture
      gradient: Gradient {
        GradientStop { position: 0.0; color: "#4f6c82" }
        GradientStop { position: 1.0; color: "#243241" }
      }

      Label {
        anchors.centerIn: parent
        text: avatar.displayName.charAt(0).toUpperCase()
        font.pixelSize: avatar.height * 0.42
        font.weight: Font.Medium
      }
    }

    Canvas {
      id: face
      anchors.fill: parent
      visible: avatar.hasPicture
      property string loaded: ""

      function refresh() {
        if (avatar.icon === "") return
        loaded = avatar.icon
        if (isImageLoaded(loaded)) requestPaint()
        else loadImage(loaded)
      }

      Component.onCompleted: refresh()
      onImageLoaded: requestPaint()
      Connections {
        target: avatar
        function onIconChanged() { face.refresh() }
        function onHasPictureChanged() { face.requestPaint() }
      }

      onPaint: {
        var context = getContext("2d")
        context.reset()
        if (!avatar.hasPicture || !isImageLoaded(loaded)) return
        context.beginPath()
        context.arc(width / 2, height / 2, width / 2, 0, Math.PI * 2)
        context.clip()
        var iw = probe.sourceSize.width
        var ih = probe.sourceSize.height
        var cover = Math.max(width / iw, height / ih)
        context.drawImage(loaded, (width - iw * cover) / 2, (height - ih * cover) / 2, iw * cover, ih * cover)
      }
    }

    Image {
      id: probe
      visible: false
      source: avatar.icon
    }

    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: "transparent"
      border.width: 1
      border.color: Qt.rgba(0.85, 0.92, 0.95, 0.35)
    }
  }

  // Clock, as on a Mac's login window.
  Column {
    anchors.horizontalCenter: parent.horizontalCenter
    y: 54 * root.s
    spacing: -2 * root.s

    Label {
      anchors.horizontalCenter: parent.horizontalCenter
      text: Qt.formatDate(root.now, "dddd, d MMMM")
      font.pixelSize: 20 * root.s
      font.weight: Font.DemiBold
    }

    Label {
      anchors.horizontalCenter: parent.horizontalCenter
      text: Qt.formatTime(root.now, "HH:mm")
      font.pixelSize: 92 * root.s
      font.weight: Font.Light
      renderType: Text.QtRendering
    }
  }

  Glass {
    id: card
    width: 380 * root.s
    height: 322 * root.s
    radius: 28 * root.s
    x: Math.round((root.width - width) / 2) + nudge
    y: Math.round(root.height * 0.55 - height / 2)
    // Repainting through the shake is wasted work; the frost stays put.
    originX: Math.round((root.width - width) / 2)

    property real nudge: 0

    SequentialAnimation {
      id: shake
      NumberAnimation { target: card; property: "nudge"; to: -12 * root.s; duration: 50 }
      NumberAnimation { target: card; property: "nudge"; to: 10 * root.s; duration: 80 }
      NumberAnimation { target: card; property: "nudge"; to: -6 * root.s; duration: 70 }
      NumberAnimation { target: card; property: "nudge"; to: 0; duration: 60 }
    }

    Avatar {
      id: portrait
      anchors.horizontalCenter: parent.horizontalCenter
      y: 30 * root.s
      width: 112 * root.s
      height: width
      icon: root.user ? root.user.icon : ""
      displayName: root.user ? root.user.displayName : ""
    }

    Label {
      id: fullName
      anchors.top: portrait.bottom
      anchors.topMargin: 16 * root.s
      anchors.horizontalCenter: parent.horizontalCenter
      width: parent.width - 48 * root.s
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
      text: root.user ? root.user.displayName : "No users"
      font.pixelSize: 22 * root.s
      font.weight: Font.DemiBold
    }

    Rectangle {
      id: field
      anchors.top: fullName.bottom
      anchors.topMargin: 22 * root.s
      anchors.horizontalCenter: parent.horizontalCenter
      width: 284 * root.s
      height: 44 * root.s
      radius: height / 2
      color: Qt.rgba(0.03, 0.05, 0.08, 0.55)
      border.width: password.activeFocus || root.failed ? 2 : 1
      border.color: root.failed ? root.copper : password.activeFocus ? root.glacier : root.rim

      TextInput {
        id: password
        anchors.fill: parent
        anchors.leftMargin: 20 * root.s
        anchors.rightMargin: 50 * root.s
        verticalAlignment: TextInput.AlignVCenter
        echoMode: TextInput.Password
        passwordCharacter: "•"
        passwordMaskDelay: 0
        clip: true
        color: root.ink
        selectionColor: root.glacier
        selectedTextColor: "#14191f"
        font.family: root.fontFamily
        font.pixelSize: 17 * root.s
        readOnly: root.signingIn
        activeFocusOnTab: true
        onTextEdited: root.failed = false
        onAccepted: root.submit()
        Keys.onUpPressed: root.selectUser(root.userIndex - 1)
        Keys.onDownPressed: root.selectUser(root.userIndex + 1)
        Keys.onEscapePressed: {
          text = ""
          root.sessionMenuOpen = false
        }
        KeyNavigation.tab: sessionButton
      }

      Label {
        anchors.verticalCenter: parent.verticalCenter
        x: 20 * root.s
        visible: password.text === ""
        text: "Password"
        color: root.quiet
        font.pixelSize: 15 * root.s
      }

      Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 6 * root.s
        anchors.verticalCenter: parent.verticalCenter
        width: 32 * root.s
        height: width
        radius: width / 2
        color: password.text !== "" ? root.glacier : Qt.rgba(1, 1, 1, 0.1)

        Label {
          anchors.centerIn: parent
          text: "→"
          color: password.text !== "" ? "#14191f" : root.quiet
          font.pixelSize: 17 * root.s
        }

        MouseArea {
          anchors.fill: parent
          onClicked: root.submit()
        }
      }
    }

    Label {
      anchors.top: field.bottom
      anchors.topMargin: 12 * root.s
      anchors.horizontalCenter: parent.horizontalCenter
      text: root.failed ? "That password didn’t work" : root.signingIn ? "Signing in…" : root.capsLock ? "Caps Lock is on" : ""
      color: root.failed || root.capsLock ? root.copper : root.quiet
      font.pixelSize: 13 * root.s
    }
  }

  // Other accounts, under the card.
  Row {
    id: userPicker
    anchors.top: card.bottom
    anchors.topMargin: 22 * root.s
    anchors.horizontalCenter: parent.horizontalCenter
    spacing: 8 * root.s
    visible: root.userCount > 1

    Repeater {
      model: userModel

      delegate: Item {
        id: choice

        readonly property bool current: index === root.userIndex
        width: 112 * root.s
        height: 76 * root.s

        Avatar {
          id: smallFace
          anchors.horizontalCenter: parent.horizontalCenter
          width: 48 * root.s
          height: width
          icon: model.icon || ""
          displayName: model.realName || model.name
          opacity: choice.current || hover.containsMouse ? 1.0 : 0.65
        }

        Rectangle {
          anchors.centerIn: smallFace
          width: smallFace.width + 8 * root.s
          height: width
          radius: width / 2
          color: "transparent"
          border.width: 2
          border.color: root.glacier
          visible: choice.current
        }

        Label {
          anchors.top: smallFace.bottom
          anchors.topMargin: 9 * root.s
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          text: model.realName || model.name
          color: choice.current ? root.ink : root.quiet
          font.pixelSize: 12 * root.s
        }

        MouseArea {
          id: hover
          anchors.fill: parent
          hoverEnabled: true
          onClicked: root.selectUser(index)
        }
      }
    }
  }

  // Session picker, bottom centre.
  Glass {
    id: sessionPill
    width: Math.max(220 * root.s, sessionName.implicitWidth + 96 * root.s)
    height: 40 * root.s
    radius: height / 2
    x: Math.round((root.width - width) / 2)
    y: Math.round(root.height - height - 40 * root.s)

    Item {
      id: sessionButton
      anchors.fill: parent
      activeFocusOnTab: true
      KeyNavigation.tab: password
      Keys.onReturnPressed: root.sessionMenuOpen = !root.sessionMenuOpen
      Keys.onEnterPressed: root.sessionMenuOpen = !root.sessionMenuOpen
      Keys.onSpacePressed: root.sessionMenuOpen = !root.sessionMenuOpen
      Keys.onUpPressed: root.sessionIndex = root.clampIndex(root.sessionIndex - 1, sessions.count)
      Keys.onDownPressed: root.sessionIndex = root.clampIndex(root.sessionIndex + 1, sessions.count)
      Keys.onEscapePressed: {
        root.sessionMenuOpen = false
        password.forceActiveFocus()
      }

      Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: "transparent"
        border.width: 2
        border.color: root.glacier
        visible: sessionButton.activeFocus
      }

      Row {
        anchors.centerIn: parent
        spacing: 8 * root.s

        Label {
          text: "Session"
          color: root.quiet
          font.pixelSize: 13 * root.s
        }

        Label {
          id: sessionName
          text: root.session ? root.session.name : "None found"
          font.pixelSize: 13 * root.s
          font.weight: Font.DemiBold
        }

        Label {
          text: root.sessionMenuOpen ? "▾" : "▴"
          color: root.quiet
          font.pixelSize: 11 * root.s
          anchors.verticalCenter: sessionName.verticalCenter
        }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: {
          sessionButton.forceActiveFocus()
          root.sessionMenuOpen = !root.sessionMenuOpen
        }
      }
    }
  }

  Glass {
    id: sessionMenu
    visible: root.sessionMenuOpen
    width: 320 * root.s
    height: sessionList.implicitHeight + 16 * root.s
    radius: 18 * root.s
    tint: 0.78
    x: Math.round((root.width - width) / 2)
    y: Math.round(sessionPill.y - height - 10 * root.s)
    z: 10

    Column {
      id: sessionList
      x: 8 * root.s
      y: 8 * root.s
      width: parent.width - 16 * root.s

      Repeater {
        model: sessionModel

        delegate: Rectangle {
          readonly property bool current: index === root.sessionIndex
          width: sessionList.width
          height: 36 * root.s
          radius: 11 * root.s
          color: rowHover.containsMouse ? Qt.rgba(0.66, 0.81, 0.87, 0.2) : current ? Qt.rgba(0.19, 0.27, 0.33, 0.9) : "transparent"

          Label {
            anchors.verticalCenter: parent.verticalCenter
            x: 14 * root.s
            width: parent.width - 44 * root.s
            elide: Text.ElideRight
            text: model.name
            font.pixelSize: 13 * root.s
          }

          Label {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 14 * root.s
            visible: parent.current
            text: "✓"
            color: root.glacier
          }

          MouseArea {
            id: rowHover
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.selectSession(index)
          }
        }
      }
    }
  }

  Image {
    x: 32 * root.s
    y: root.height - height - 40 * root.s
    width: 36 * root.s
    height: width
    sourceSize: Qt.size(width * 2, height * 2)
    source: "everest-peak.svg"
  }

  Label {
    x: 78 * root.s
    y: root.height - 70 * root.s
    text: "Everest"
    font.pixelSize: 16 * root.s
    font.weight: Font.DemiBold
  }

  component PowerButton: Rectangle {
    property alias text: caption.text
    signal activated()

    width: caption.implicitWidth + 28 * root.s
    height: 40 * root.s
    radius: height / 2
    color: press.containsMouse || activeFocus ? Qt.rgba(0.66, 0.81, 0.87, 0.2) : Qt.rgba(0.05, 0.07, 0.1, 0.45)
    border.width: 1
    border.color: activeFocus ? root.glacier : root.rim
    activeFocusOnTab: true
    Keys.onReturnPressed: activated()
    Keys.onSpacePressed: activated()

    Label {
      id: caption
      anchors.centerIn: parent
      font.pixelSize: 13 * root.s
    }

    MouseArea {
      id: press
      anchors.fill: parent
      hoverEnabled: true
      onClicked: parent.activated()
    }
  }

  Row {
    anchors.right: parent.right
    anchors.rightMargin: 32 * root.s
    y: root.height - height - 40 * root.s
    spacing: 10 * root.s

    PowerButton {
      text: "Sleep"
      visible: sddm.canSuspend
      onActivated: sddm.suspend()
    }

    PowerButton {
      text: "Restart"
      visible: sddm.canReboot
      onActivated: sddm.reboot()
    }

    PowerButton {
      text: "Shut Down"
      visible: sddm.canPowerOff
      onActivated: sddm.powerOff()
    }
  }
}
