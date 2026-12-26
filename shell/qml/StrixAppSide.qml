// The left side of the Strix app: its name with the way back, the search, the parts with what waits
// in each, and at the foot who is signed in and how fresh what one sees is. Narrow, only the
// symbols show. A hair line parts it from the page.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    readonly property int inset: narrow ? Theme.space3 : Theme.space4

    required property var app
    readonly property var store: app.store
    property bool narrow: false
    /// The homelab does not answer
    readonly property bool away: !!(root.store.trouble.items || root.store.trouble.homelab)
    signal searched()

    width: narrow ? Theme.control + 2 * inset : 236
    Rectangle { anchors.right: parent.right; width: Theme.lineHair; height: parent.height; color: Theme.border; z: 1 }

    /// What waits in a part, in a figure; nothing where nothing does
    function count(id) {
        if (id === "update") return Updater.available ? "New" : ""
        const n = id === "todos" ? root.store.todos.filter(t => t.due && root.store.away(t.due) <= 0).length
            : id === "tickets" ? root.store.wrong.length : id === "homelab" ? root.store.down.length + root.store.unread.length : 0
        return n > 0 ? String(n) : ""
    }

    Column {
        id: top
        x: root.inset
        y: Theme.space5
        width: root.width - 2 * root.inset
        spacing: Theme.space2

        Item {
            width: parent.width
            height: Theme.control
            Owl { id: owl; dir: Quickshell.env("STRIX_LOGOS") || ""; x: root.narrow ? (parent.width - width) / 2 : 0; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22 }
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
        // Looks like the field it opens (StrixAppSearch)
        Rectangle {
            id: finder
            width: parent.width
            height: Theme.control
            radius: Theme.radiusMd
            color: over.hovered ? Theme.fieldOver : Theme.fieldGround
            opacity: root.store.signedIn ? 1 : Theme.dimDisabled
            Behavior on color { ColorAnimation { duration: Theme.durFast } }
            Lit { radius: parent.radius; dust: 0; lies: 0.8; answers: false }
            Icon { x: root.narrow ? (parent.width - width) / 2 : Theme.space3; anchors.verticalCenter: parent.verticalCenter; name: "search"; color: Theme.textMuted; hovered: over.hovered }
            Label { visible: !root.narrow; x: Theme.icon + 2 * Theme.space3; anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; text: "Search" }
            KeyCaps { visible: !root.narrow; anchors { right: parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter } keys: "Ctrl K" }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: root.store.signedIn; onTapped: root.searched() }
            StrixAppFocus { name: "Search"; enabled: root.store.signedIn; onPressed: root.searched() }
        }
    }

    Item {
        id: list
        y: top.y + top.height + Theme.space5
        width: root.width - Theme.lineHair
        height: rows.count * row
        readonly property int row: Theme.control + Theme.space1
        Glide { inset: Theme.space2; target: rows.count > 0 ? rows.itemAt(root.app.parts.findIndex(p => p.id === root.app.part)) : null; visible: !!target }
        Repeater {
            id: rows
            model: root.app.parts
            ListRow {
                required property var modelData
                required property int index
                y: index * list.row
                width: list.width
                height: list.row
                leftInset: Theme.space2
                rightInset: Theme.space2
                leftPadding: root.narrow ? (width - Theme.icon) / 2 : root.inset + Theme.space1
                rightPadding: root.inset
                spacing: Theme.space3
                text: root.narrow ? "" : modelData.title
                iconName: modelData.icon
                detail: root.narrow ? "" : root.count(modelData.id)
                selected: root.app.part === modelData.id
                glide: true
                Accessible.name: modelData.title
                onClicked: root.app.go(modelData.id)
            }
        }
    }

    Column {
        visible: !root.narrow && root.store.signedIn
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: root.inset + Theme.space1 }
        spacing: Theme.space1
        Person { name: root.store.status ? String(root.store.status.user || "") : "" }
        Source { visible: !root.away; service: "Homelab" }
        // The words of Source for this are wider than the list
        Label { visible: root.away; width: parent.width; elide: Text.ElideRight; textStyle: "caption"; color: Theme.warning; text: "Unreachable since " + Qt.formatTime(root.store.fresh, "hh:mm") }
    }
}
