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
    readonly property int columns: Math.max(1, Math.floor((flick.width + Theme.space3) / (280 + Theme.space3)))

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space4 }
        reading: "Notes"
        caption: root.store ? root.store.notes.length + (root.store.notes.length === 1 ? " note" : " notes") : ""
        aside: SearchField { id: finder; width: 220; placeholderText: "Find a note" }
    }
    StrixAppAdd {
        id: field
        store: root.store
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: Theme.space4 }
        placeholderText: "A new note: its first line, Return opens it"
        make: text => ({ kind: "note", title: text })
        onMade: thing => { if (thing && thing.key) root.app.show(thing.key) }
    }
    EmptyState {
        visible: !!root.store && root.notes.length === 0
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.space5, 420)
        title: root.words !== "" ? "No note says that." : "No notes yet."
        text: root.words !== "" ? "Ctrl K looks through everything else too." : "Write the first line above. GLaDOS and Claude can write notes as well."
    }
    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; topMargin: Theme.space3 }
        contentHeight: grid.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Grid {
            id: grid
            columns: root.columns
            spacing: Theme.space3
            Repeater {
                model: root.notes
                Surface {
                    id: card
                    required property var modelData
                    width: (flick.width - (root.columns - 1) * Theme.space3) / root.columns
                    height: 148
                    elevation: "none"
                    tint: root.app.item === modelData.key || over.hovered ? Theme.surfaceRaised : Theme.surface
                    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.app.show(card.modelData.key) }
                    StrixAppFocus { name: card.modelData.title; radius: Theme.radiusLg; onPressed: root.app.show(card.modelData.key) }
                    Label { id: name; x: Theme.space4; y: Theme.space3; width: parent.width - 2 * x; textStyle: "heading"; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap; text: card.modelData.title }
                    Label {
                        anchors { left: name.left; right: name.right; top: name.bottom; bottom: foot.top; topMargin: Theme.space1; bottomMargin: Theme.space2 }
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        verticalAlignment: Text.AlignTop
                        text: Markdown.brief(card.modelData.body)
                    }
                    Row {
                        id: foot
                        anchors { left: name.left; bottom: parent.bottom; bottomMargin: Theme.space3 }
                        spacing: Theme.space3
                        Label { textStyle: "caption"; color: Theme.textFaint; text: root.store.ago(card.modelData.updated_at) }
                        Label { textStyle: "caption"; color: Theme.textFaint; text: card.modelData.key }
                    }
                }
            }
        }
    }
}
