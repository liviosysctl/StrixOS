// One kind in the shelf: small and live, with its name, and a tick when one of it stands on the
// desktop. A press chooses it, a double press puts it on the desktop, a drag carries it there.
import QtQuick
import Strix
import qs.widgets
import qs.widgets.parts

Item {
    id: tile
    required property var modelData
    required property int index
    required property var shelf
    /// The grid of the shelf it stands in
    required property GridView view
    // By its id: the view hands out copies
    readonly property bool chosen: !!tile.shelf.chosen && tile.shelf.chosen.id === modelData.id
    width: view.cellWidth
    height: view.cellHeight
    Accessible.role: Accessible.ListItem
    Accessible.name: modelData.name + ". " + modelData.text
    Accessible.selected: chosen
    Accessible.onPressAction: { tile.view.currentIndex = tile.index; tile.shelf.put() }

    Rectangle {
        anchors { fill: parent; margins: 2 }
        radius: Theme.radiusLg
        color: Theme.alpha(Theme.text, tile.chosen ? 0.1 : over.hovered ? 0.05 : 0)
        border.width: tile.chosen ? 1 : 0
        border.color: tile.chosen && tile.view.activeFocus ? Theme.focus : Theme.alpha(Theme.text, 0.24)
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
    }
    Preview {
        id: small
        readonly property var cells: Kinds.sizes[tile.modelData.sizes.includes("small") ? "small" : tile.modelData.sizes[0]]
        x: Math.round((parent.width - width) / 2)
        y: Theme.space3
        width: Math.min(104, parent.width - 2 * Theme.space3)
        height: 104
        type: tile.modelData.id
        w: cells.w
        h: cells.h
        live: tile.shelf.open
    }
    Row {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.space2 }
        spacing: Theme.space1
        Icon { visible: !!tile.shelf.standing[tile.modelData.id]; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 12; color: Theme.textMuted }
        Label { width: Math.min(implicitWidth, tile.width - Theme.space5); elide: Text.ElideRight; text: tile.modelData.name; textStyle: "caption"; color: tile.chosen || over.hovered ? Theme.text : Theme.textMuted }
    }
    HoverHandler { id: over; cursorShape: Qt.OpenHandCursor }
    TapHandler { onTapped: { tile.view.currentIndex = tile.index; tile.view.forceActiveFocus() } onDoubleTapped: { tile.view.currentIndex = tile.index; tile.shelf.put() } }
    Carry { shelf: tile.shelf; kind: tile.modelData.id; cells: tile.chosen ? tile.shelf.cells : Kinds.sizes[tile.modelData.sizes[0]] }
}
