import QtQuick

// One card of an OverlayGlass: its glass starts a little smaller than the card
// and swells past it into place.
LayerMaterialShape {
  id: root

  readonly property OverlayGlass overlay: resolvedGroup as OverlayGlass

  readonly property real inset: overlay && overlay.quick ? 0.03 : 0.07
  originRect: Qt.rect(localRect.x + localRect.width * inset, localRect.y + localRect.height * inset, localRect.width * (1 - 2 * inset), localRect.height * (1 - 2 * inset))
  originRadius: localRadius
  grow: overlay ? overlay.arrival : 1

  // Closing wipes what a card says, a password or a key: its glass leaves from
  // where it stood, and does not jump to the size of an empty card.
  Connections {
    target: root.overlay
    function onShownChanged() {
      var leaves = !root.overlay.shown && root.publishable
      root.heldRadius = leaves ? root.localRadius : 0
      root.heldRect = leaves ? root.localRect : Qt.rect(0, 0, 0, 0)
    }
  }
}
