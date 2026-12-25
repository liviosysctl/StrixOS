// The notes in the Strix app: the newest first, looked through by their words. A click opens one
// beside them, where it is read and written (StrixAppItem).
import QtQuick
import Strix
import "StrixAppMarkdown.js" as Markdown

Item {
    id: root

    property var app
    property bool shown: false
    /// What Page Up and Page Down turn
    readonly property Item scroller: flick
    readonly property var store: app ? app.store : null
    /// It is seen and knows where to ask
    readonly property bool live: shown && store !== null
    onLiveChanged: if (live) store.loadNotes()

    readonly property string words: finder.text.trim().toLowerCase()
    readonly property var notes: !store ? [] : store.notes.filter(n => root.words === "" || (n.title + " " + n.body + " " + (n.tags || []).join(" ")).toLowerCase().indexOf(root.words) >= 0)
        .slice().sort((a, b) => new Date(b.updated_at) - new Date(a.updated_at))
    readonly property bool roomy: width > 640

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        reading: "Notes"
        caption: root.store ? root.store.notes.length + (root.store.notes.length === 1 ? " note" : " notes") : ""
        aside: SearchField { id: finder; width: 220; placeholderText: "Find a note" }
    }
    StrixAppAdd {
        id: field
        store: root.store
        anchors { left: parent.left; top: head.bottom; topMargin: Theme.space5 }
        width: Math.min(parent.width, widest)
        placeholderText: "A new note: its first line"
        make: text => ({ kind: "note", title: text })
        onMade: thing => { if (thing && thing.key) root.app.show(thing.key) }
    }
    EmptyState {
        visible: !!root.store && root.notes.length === 0
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.space5, 420)
        title: root.words !== "" ? "No note has these words." : "There are no notes yet."
        text: root.words !== "" ? "Ctrl K searches everything else too." : "Write the first line above. GLaDOS and Claude can write notes as well."
    }
    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; leftMargin: -Theme.space2; rightMargin: -Theme.space2; topMargin: Theme.space4 }
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: list
            width: flick.width
            Repeater {
                model: root.notes
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool lit: over.hovered || root.app.item === modelData.key
                    width: list.width
                    height: Theme.control + Theme.space2
                    Rectangle { visible: row.index > 0; x: Theme.space2; width: parent.width - 2 * x; height: Theme.lineHair; color: Theme.border }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusMd
                        color: row.lit ? Theme.surfaceRaised : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.durFast } }
                    }
                    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.app.show(row.modelData.key) }
                    StrixAppFocus { name: row.modelData.title; onPressed: root.app.show(row.modelData.key) }
                    Label {
                        id: name
                        anchors.verticalCenter: parent.verticalCenter
                        x: Theme.space2
                        width: root.roomy ? Math.round(parent.width * 0.3) : age.x - x - Theme.space3
                        textStyle: "label"
                        elide: Text.ElideRight
                        text: row.modelData.title
                    }
                    // How it begins, where there is room for it
                    Label {
                        visible: root.roomy
                        anchors { left: name.right; right: age.left; leftMargin: Theme.space4; rightMargin: Theme.space4; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        text: Markdown.brief(row.modelData.body)
                    }
                    Label { id: age; anchors { right: key.left; rightMargin: Theme.space4; verticalCenter: parent.verticalCenter } width: 84; horizontalAlignment: Text.AlignRight; textStyle: "caption"; color: Theme.textMuted; text: root.store.ago(row.modelData.updated_at) }
                    Label { id: key; anchors { right: parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter } width: 64; horizontalAlignment: Text.AlignRight; textStyle: "caption"; color: Theme.textFaint; text: row.modelData.key }
                }
            }
        }
    }
}
