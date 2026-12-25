// What fits what is being typed in the field: the staff after @, the commands after /. The arrows
// choose, Enter and Tab take it, Escape lets it go.
import QtQuick
import Strix
import ".."
import "ChatComplete.js" as Complete

// look: plate because it lies over the talk while a name or a command is chosen
Surface {
    id: root

    required property var store
    /// The TextEdit it helps
    required property TextEdit words
    /// Whom one can name here
    property var who: []
    property bool dismissed: false
    signal manage()

    readonly property var hit: Complete.typing(root.words.text, root.words.cursorPosition)
    readonly property var things: {
        if (!root.hit) return []
        if (root.hit.kind === "name") return Complete.fitting(root.hit.word, root.store.staff.filter(s => root.who.length < 2 || root.who.indexOf(s.id) >= 0).map(s => ({ word: Complete.handle(s.name), text: s.job, id: s.id }))).slice(0, 8)
        return Complete.fitting(root.hit.word, root.store.commands.map(c => ({ word: c.name, text: c.about, id: "" }))).slice(0, 8)
    }
    readonly property bool shown: root.words.activeFocus && !root.dismissed && root.hit !== null && (root.things.length > 0 || root.hit.kind === "command")
    /// Which one is chosen; after the commands stands the way to change them
    property int at: 0
    readonly property int last: root.things.length - (root.hit && root.hit.kind === "command" ? 0 : 1)
    onHitChanged: { root.at = 0; if (!root.hit) root.dismissed = false }

    function take(i) {
        const t = root.things[i === undefined ? root.at : i]
        if (!t) { root.manage(); return }
        const done = Complete.taken(root.words.text, root.hit, t.word)
        root.words.text = done.text
        root.words.cursorPosition = done.cursor
    }
    /// True when the key was for the list
    function key(event) {
        if (!root.shown) return false
        if (event.key === Qt.Key_Down) root.at = (root.at + 1) % (root.last + 1)
        else if (event.key === Qt.Key_Up) root.at = (root.at + root.last) % (root.last + 1)
        else if (event.key === Qt.Key_Tab || (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && event.modifiers === Qt.NoModifier && root.things.length > 0) root.take()
        else if (event.key === Qt.Key_Escape) root.dismissed = true
        else return false
        return true
    }

    visible: root.shown
    elevation: "pop"
    inset: Theme.space1
    height: list.implicitHeight + 2 * root.inset
    Rectangle { anchors.fill: parent; z: -1; radius: root.radius; color: Theme.surfaceRaised; border { width: Theme.lineHair; color: Theme.borderStrong } }
    Column {
        id: list
        x: root.inset
        y: root.inset
        width: parent.width - 2 * x
        Repeater {
            model: root.things
            ListRow {
                id: row
                required property var modelData
                required property int index
                width: list.width
                focusPolicy: Qt.NoFocus
                highlighted: root.at === row.index
                onClicked: root.take(row.index)
                contentItem: Item {
                    StaffMark { id: face; visible: row.modelData.id !== ""; anchors.verticalCenter: parent.verticalCenter; who: row.modelData.id || "glados"; size: 20 }
                    Label { id: name; x: face.visible ? 28 : 0; width: 120; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; font.family: face.visible ? Theme.sans : Theme.mono; font.pixelSize: face.visible ? 13 : 12; text: (face.visible ? "" : "/") + row.modelData.word }
                    Label { anchors { left: name.right; leftMargin: Theme.space3; right: parent.right; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; color: Theme.textMuted; text: row.modelData.text || "" }
                }
            }
        }
        ListRow {
            visible: root.hit !== null && root.hit.kind === "command"
            width: list.width
            focusPolicy: Qt.NoFocus
            highlighted: root.at === root.things.length
            iconName: "sliders-horizontal"
            text: root.store.commands.length > 0 ? "Change the commands" : "Make the first command"
            onClicked: root.manage()
        }
    }
}
