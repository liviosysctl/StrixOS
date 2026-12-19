// A tile on the Aperture grid (Aperture.qml). It stands on its cells and glides when the layout
// changes. Arranging (the pencil in the head of Aperture) makes the tiles movable: the whole tile
// is the handle, the corner at the lower right sets the size in whole cells, a ghost shows where
// it lands while the others make room live, and nothing moves by accident outside arranging. The
// arrow in its head opens the detail over the grid instead of pushing the others aside.
import QtQuick
import Strix

Item {
    id: tile

    required property var ap
    /// { id, kind, title, x, y, w, h, minW, minH, maxW, maxH, plate }
    required property var spec
    /// Its place now (the preview while something is dragged, else the layout)
    required property var place
    required property real cellW
    required property real cellH
    required property real gap
    property bool editing: false
    /// Its number for Super Alt and a digit, in reading order
    property int number: 0

    signal grabbed()
    signal dragged(real px, real py)
    signal sized(real pw, real ph)
    signal released()
    signal expand()
    signal remove()

    readonly property bool held: moveDrag.active || sizeDrag.active
    readonly property real homeX: place.x * (cellW + gap)
    readonly property real homeY: place.y * (cellH + gap)
    readonly property real homeW: place.w * cellW + (place.w - 1) * gap
    readonly property real homeH: place.h * cellH + (place.h - 1) * gap

    // While it is dragged it follows the pointer; else it stands on its cells
    property real dragDX: 0
    property real dragDY: 0
    property real sizeDW: 0
    property real sizeDH: 0
    x: homeX + (moveDrag.active ? dragDX : 0)
    y: homeY + (moveDrag.active ? dragDY : 0)
    width: sizeDrag.active ? Math.max(cellW, sizeStartW + sizeDW) : homeW
    height: sizeDrag.active ? Math.max(cellH, sizeStartH + sizeDH) : homeH
    z: held ? 10 : 0
    property real sizeStartW: 0
    property real sizeStartH: 0

    Behavior on x { enabled: !tile.held; NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: !tile.held; NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: !tile.held; NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: !tile.held; NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }

    Rectangle {
        id: face
        anchors.fill: parent
        radius: Theme.radiusLg
        color: Theme.surfaceRaised
        border.width: tile.editing ? Theme.lineBold : Theme.lineHair
        border.color: tile.held ? Theme.accent : tile.editing ? Theme.borderStrong : Theme.border
        scale: tile.held ? 1.015 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durFast } }
    }

    // The head: number, title, what it is about, and its buttons
    Item {
        id: head
        x: Theme.space3
        y: Theme.space2
        width: parent.width - 2 * Theme.space3
        height: Theme.control
        Label {
            id: numberLabel
            visible: tile.number > 0 && tile.number < 10
            anchors.verticalCenter: parent.verticalCenter
            textStyle: "code"
            color: Theme.textFaint
            text: tile.number
        }
        Label {
            x: numberLabel.visible ? numberLabel.width + Theme.space2 : 0
            width: buttons.x - x - Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            textStyle: "label"
            elide: Text.ElideRight
            text: tile.spec.title
        }
        Row {
            id: buttons
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Theme.space1
            IconButton {
                visible: !tile.editing
                iconName: "arrow-up-right"
                onClicked: tile.expand()
            }
            IconButton {
                visible: tile.editing
                iconName: "x"
                danger: true
                onClicked: tile.remove()
            }
        }
    }

    ApContent {
        x: Theme.space3
        y: head.y + head.height + Theme.space1
        width: parent.width - 2 * Theme.space3
        height: parent.height - y - Theme.space3
        ap: tile.ap
        // Its size as it stands now: the content shows as much as that holds
        tile: Object.assign({}, tile.spec, { w: tile.place.w, h: tile.place.h })
        clip: true
        // Arranging is not using: the content takes no clicks then
        enabled: !tile.editing
    }

    // Arranging: the tile is the handle
    DragHandler {
        id: moveDrag
        enabled: tile.editing
        target: null
        dragThreshold: 4
        onActiveChanged: {
            if (active) { tile.dragDX = 0; tile.dragDY = 0; tile.grabbed() }
            else tile.released()
        }
        onTranslationChanged: {
            tile.dragDX = translation.x
            tile.dragDY = translation.y
            tile.dragged(tile.homeX + translation.x, tile.homeY + translation.y)
        }
    }
    HoverHandler { enabled: tile.editing; cursorShape: moveDrag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }

    // The corner that sets the size
    Item {
        visible: tile.editing
        width: 28
        height: 28
        anchors { right: parent.right; bottom: parent.bottom }
        Canvas {
            anchors.fill: parent
            onPaint: {
                const g = getContext("2d")
                g.reset()
                g.strokeStyle = Theme.textMuted
                g.lineWidth = 2
                g.lineCap = "round"
                for (const o of [8, 14, 20]) { g.beginPath(); g.moveTo(width - 6, height - o); g.lineTo(width - o, height - 6); g.stroke() }
            }
        }
        HoverHandler { cursorShape: Qt.SizeFDiagCursor }
        DragHandler {
            id: sizeDrag
            target: null
            dragThreshold: 2
            onActiveChanged: {
                if (active) { tile.sizeStartW = tile.homeW; tile.sizeStartH = tile.homeH; tile.sizeDW = 0; tile.sizeDH = 0; tile.grabbed() }
                else tile.released()
            }
            onTranslationChanged: {
                tile.sizeDW = translation.x
                tile.sizeDH = translation.y
                tile.sized(tile.sizeStartW + translation.x, tile.sizeStartH + translation.y)
            }
        }
    }
}
