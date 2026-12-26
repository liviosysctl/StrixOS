// The left side of the Strix app: its name with the way back, and the parts with what waits in each.
// Narrow, only the symbols show. A hair line parts it from the page.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    readonly property int inset: Theme.space3

    required property var app
    property bool narrow: false

    width: narrow ? Theme.control + 2 * inset : 220
    Rectangle { anchors.right: parent.right; width: Theme.lineHair; height: parent.height; color: Theme.border }

    /// What waits in a part, in a word; nothing where nothing does
    function waits(id) { return id === "update" && Updater.available ? "New" : "" }

    Item {
        id: top
        x: root.inset
        y: root.inset
        width: root.width - 2 * root.inset
        height: Theme.control
        Owl { id: owl; dir: Quickshell.env("STRIX_LOGOS") || ""; x: root.narrow ? (parent.width - width) / 2 : Theme.space1; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22 }
        Label { visible: !root.narrow; anchors { left: owl.right; leftMargin: Theme.space2; verticalCenter: parent.verticalCenter } textStyle: "title"; text: "Strix" }
        IconButton {
            visible: !root.narrow
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            iconName: "chevron-left"
            enabled: root.app.canBack
            Accessible.name: "Back"
            onClicked: root.app.back()
        }
    }

    Item {
        id: list
        x: root.inset
        y: top.y + top.height + Theme.space3
        width: root.width - 2 * root.inset
        height: rows.count * (Theme.control + 2)
        Glide { target: rows.count > 0 ? rows.itemAt(root.app.parts.findIndex(p => p.id === root.app.part)) : null; visible: !!target }
        Repeater {
            id: rows
            model: root.app.parts
            ListRow {
                required property var modelData
                required property int index
                y: index * (Theme.control + 2)
                width: list.width
                text: root.narrow ? "" : modelData.title
                iconName: modelData.icon
                detail: root.narrow ? "" : root.waits(modelData.id)
                selected: root.app.part === modelData.id
                glide: true
                Accessible.name: modelData.title
                onClicked: root.app.go(modelData.id)
            }
        }
    }
}
