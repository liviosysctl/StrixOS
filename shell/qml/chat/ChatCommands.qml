// The commands of Livio: a word after a slash and the text that goes out for it. {} in it is
// what he typed after the word.
import QtQuick
import Strix
import ".."

ChatPanel {
    id: root

    readonly property var store: root.app.store
    property string leaving: ""
    /// The command that is changed, {} for a new one, null for none
    property var form: null
    title: "Commands"
    acts: [ChatAct { visible: root.form === null; iconName: "plus"; says: "New command"; onClicked: root.form = {} }]
    Component.onCompleted: if (root.store.commands.length === 0) root.form = {}

    function keep(command) {
        const was = root.form.name, store = root.store
        store.link.ask("command_put", command, () => {
            if (root) root.form = null
            if (was && was !== command.name) store.link.ask("command_drop", { name: was }, () => store.read("commands"), store.complain)
            else store.read("commands")
        }, store.complain)
    }
    function drop(command) {
        root.leaving = command.name
        undo.offer("Deleted /" + command.name, () => root.leaving = "", () => root.gone(command.name))
    }
    function gone(name) {
        const store = root.store
        store.link.ask("command_drop", { name: name }, () => { store.read("commands"); if (root) root.leaving = "" }, why => { store.complain(why); if (root) root.leaving = "" })
    }

    Flickable {
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: undo.top; leftMargin: -Theme.space1; rightMargin: root.inset - Theme.space1 }
        contentHeight: all.implicitHeight + Theme.space4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: all
            x: Theme.space1
            width: parent.width - 2 * x
            Loader { active: root.form !== null && root.form.name === undefined; visible: active; width: parent.width; sourceComponent: form }
            Repeater {
                model: root.store.commands.filter(c => c.name !== root.leaving)
                Column {
                    id: command
                    required property var modelData
                    readonly property bool open: root.form !== null && root.form.name === modelData.name
                    width: all.width
                    Item {
                        visible: !command.open
                        width: parent.width
                        height: words.y + words.implicitHeight + Theme.space3
                        HoverHandler { id: over }
                        Label { id: name; y: Theme.space3; font { family: Theme.mono; pixelSize: 12 } text: "/" + command.modelData.name }
                        Label { anchors { left: name.right; leftMargin: Theme.space3; right: acts.shown ? acts.left : parent.right; baseline: name.baseline } elide: Text.ElideRight; text: command.modelData.about || "" }
                        Label { id: words; anchors { left: parent.left; right: parent.right; top: name.bottom; topMargin: Theme.space1 } wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; color: Theme.textMuted; text: command.modelData.text }
                        ChatActs {
                            id: acts
                            near: over.hovered
                            anchors { right: parent.right; top: parent.top; topMargin: 6 }
                            ChatAct { iconName: "pencil"; says: "Change it"; onClicked: root.form = command.modelData }
                            ChatAct { iconName: "trash-2"; says: "Delete it"; onClicked: root.drop(command.modelData) }
                        }
                    }
                    Loader { active: command.open; visible: active; width: parent.width; sourceComponent: form }
                    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                }
            }
        }
    }
    Component { id: form; ChatCommandForm { command: root.form; taken: root.store.commands.map(c => c.name).filter(n => n !== root.form.name); onShut: root.form = null; onKept: command => root.keep(command) } }
    UndoLine { id: undo; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; rightMargin: root.inset; bottomMargin: Theme.space3 } active: root.app.shown }
}
