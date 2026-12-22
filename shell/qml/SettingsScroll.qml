// The bar at the right of a page of Settings that is longer than the window: how far it is, and a
// handle to pull. Faint until the pointer or the page moves.
import QtQuick
import Strix

Rectangle {
    id: root

    required property Flickable flick
    /// Something moves the page or the pointer is over it
    property bool lit: false

    readonly property real share: root.flick.height / Math.max(1, root.flick.contentHeight)

    visible: root.share < 1
    y: root.flick.y + root.flick.contentY * root.share
    width: Theme.space1
    height: Math.max(Theme.space6, root.flick.height * root.share)
    radius: width / 2
    color: Theme.text
    opacity: pull.active || over.hovered ? 0.5 : root.lit ? 0.28 : 0.12
    Behavior on opacity { NumberAnimation { duration: Theme.durBase } }

    HoverHandler { id: over }
    DragHandler {
        id: pull
        target: null
        property real from: 0
        onActiveChanged: if (active) from = root.flick.contentY
        onActiveTranslationChanged: {
            const end = root.flick.contentHeight - root.flick.height
            root.flick.contentY = Math.max(0, Math.min(end, from + activeTranslation.y / root.share))
        }
    }
}
