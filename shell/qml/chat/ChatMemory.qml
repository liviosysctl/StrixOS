// What one of the staff remembers of Livio and his things, entry by entry: added to, changed where it
// stands, forgotten, with a way back for a few seconds.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

Item {
    id: root

    required property var app
    required property string who
    readonly property var link: root.app.store.link
    ChatCall { id: line; store: root.app.store }
    /// null while it is read
    property var entries: null
    property string trouble: ""
    property int leaving: 0
    property int changing: 0

    onWhoChanged: root.load()
    Component.onCompleted: root.load()
    function load() {
        root.trouble = ""
        const who = root.who
        line.ask("memory", { id: who }, r => { if (root.who === who) root.entries = (r || []).slice().sort((a, b) => String(b.at).localeCompare(String(a.at))) }, why => root.trouble = why)
    }
    function add() {
        const words = fresh.text.trim()
        if (words === "") return
        line.ask("memory_add", { id: root.who, text: words }, () => { fresh.text = ""; root.load() }, why => fresh.error = why)
    }
    /// The entry is read again, and the keys go back to the field above the list
    function rest() { fresh.field.forceActiveFocus(); root.changing = 0 }
    function change(entry, words) {
        root.rest()
        if (words === "" || words === entry.text) return
        root.entries = root.entries.map(e => e.id === entry.id ? Object.assign({}, e, { text: words }) : e)
        line.ask("memory_change", { memory: entry.id, text: words }, null, why => { root.app.store.complain(why); root.load() })
    }
    /// Also when the panel closes, so it goes over the link itself
    function drop(id) {
        const store = root.app.store
        root.link.ask("memory_drop", { memory: id }, () => { if (root) root.load() }, why => { store.complain(why); if (root) root.leaving = 0 })
    }
    function forget(entry) {
        root.rest()
        root.leaving = entry.id
        undo.offer("Forgot " + undo.title(entry.text), () => root.leaving = 0, () => root.drop(entry.id))
    }

    TextField { id: fresh; width: parent.width; placeholderText: "Something it should remember"; onTextChanged: error = ""; onAccepted: root.add() }
    ChatWait { anchors { fill: list } visible: root.entries === null; trouble: root.trouble; text: "It is being read"; onAgain: root.load() }
    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: fresh.bottom; bottom: undo.top; topMargin: Theme.space2; rightMargin: -Theme.space1 }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: (root.entries || []).filter(e => e.id !== root.leaving)
        delegate: Item {
            id: entry
            required property var modelData
            readonly property bool open: root.changing === modelData.id
            width: ListView.view.width - Theme.space1
            height: words.implicitHeight + 2 * Theme.space3
            HoverHandler { id: over }
            ChatWords {
                id: words
                y: Theme.space3
                width: parent.width - side.width - Theme.space3
                readOnly: !entry.open
                activeFocusOnTab: entry.open
                small: true
                text: entry.modelData.text
                onSent: root.change(entry.modelData, text.trim())
                Keys.onEscapePressed: { text = entry.modelData.text; root.rest() }
            }
            Item {
                id: side
                // Beside the first line of the entry
                anchors.right: parent.right
                y: words.y + (Theme.styles.body.lineHeight - height) / 2
                width: 64
                height: Theme.control
                Label { visible: !acts.shown; anchors { right: parent.right; verticalCenter: parent.verticalCenter } textStyle: "caption"; color: Theme.textFaint; text: Lists.when(entry.modelData.at) }
                ChatActs {
                    id: acts
                    near: over.hovered || entry.open
                    anchors.right: parent.right
                    ChatAct { iconName: entry.open ? "check" : "pencil"; says: entry.open ? "Keep it" : "Change it"; onClicked: if (entry.open) root.change(entry.modelData, words.text.trim()); else { root.changing = entry.modelData.id; words.forceActiveFocus(); words.cursorPosition = words.length } }
                    ChatAct { iconName: "trash-2"; says: "Forget it"; onClicked: root.forget(entry.modelData) }
                }
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.border }
        }
        Label { visible: root.entries !== null && list.count === 0; width: parent.width; topPadding: Theme.space3; wrapMode: Text.WordWrap; color: Theme.textMuted; text: "It remembers nothing yet. What it learns in your chats is listed here." }
    }
    UndoLine { id: undo; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Theme.space3 } active: root.app.shown }
}
