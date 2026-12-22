// The to-dos in the Strix app, in the order they press: overdue, today, this week, later, and those
// without a day by their lists. One line adds one: "Call the bank !fri #home". A tick can be taken
// back for a few seconds.
import QtQuick
import Strix

Item {
    id: root

    property var app
    property bool shown: false
    /// What Page Up and Page Down turn
    readonly property Item scroller: flick
    readonly property var store: app ? app.store : null
    property int view: 0
    property string list: ""
    /// Ticked or deleted a moment ago: gone from the list, not yet from the backend
    property var going: ({})
    onViewChanged: if (view === 1 && store) store.loadDone()

    readonly property var all: !store ? [] : (view === 0 ? store.todos : store.done).filter(t => !going[t.key] && (list === "" || (t.list || "") === list))
    readonly property var names: !store ? [] : [...new Set(store.todos.map(t => t.list || "").filter(l => l !== ""))].sort()
    readonly property var groups: {
        if (!store) return []
        if (view === 1) return [{ title: "", todos: root.all }]
        const by = [["Overdue", t => t.due && store.away(t.due) < 0], ["Today", t => t.due && store.away(t.due) === 0], ["This week", t => t.due && store.away(t.due) > 0 && store.away(t.due) <= 7],
            ["Later", t => t.due && store.away(t.due) > 7], ["Without a day", t => !t.due]]
        return by.map(g => ({ title: g[0], todos: root.all.filter(g[1]).sort((a, b) => a.due && b.due ? new Date(a.due) - new Date(b.due) : new Date(b.created_at) - new Date(a.created_at)) })).filter(g => g.todos.length > 0)
    }
    function leave(todo, patch, words) {
        root.going = Object.assign({}, root.going, { [todo.key]: true })
        const back = () => { const g = Object.assign({}, root.going); delete g[todo.key]; root.going = g }
        undo.offer(words + " " + undo.title(todo.title), back, () => { if (patch) root.store.change(todo.key, patch, back); else root.store.remove(todo.key, back) })
    }

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space4 }
        reading: "To-dos"
        caption: {
            if (!root.store) return ""
            const late = root.store.todos.filter(t => t.due && root.store.away(t.due) < 0).length
            return root.store.todos.length + " open" + (late > 0 ? " · " + late + " overdue" : "")
        }
        aside: Segmented { model: ["Open", "Done"]; currentIndex: root.view; onActivated: index => root.view = index }
    }

    Surface {
        id: plate
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space4 }
        elevation: "none"
        TextField {
            id: field
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space4 }
            placeholderText: "A new to-do: Call the bank !fri #home"
            onAccepted: {
                if (text.trim() === "") return
                const item = root.store.parseTodo(text)
                if (item.title === "") { shake(); return }
                if (root.list !== "" && !item.list) item.list = root.list
                text = ""
                root.store.create(item)
            }
        }
        Flow {
            id: chips
            visible: root.names.length > 0 && root.view === 0
            anchors { left: parent.left; right: parent.right; top: field.bottom; leftMargin: Theme.space4; rightMargin: Theme.space4; topMargin: visible ? Theme.space2 : 0 }
            height: visible ? implicitHeight : 0
            spacing: Theme.space1
            Repeater {
                model: [""].concat(root.names)
                Chip { required property string modelData; plate: false; on: root.list === modelData; text: modelData === "" ? "All" : modelData; onClicked: root.list = modelData }
            }
        }
        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: chips.bottom; bottom: undo.top; leftMargin: Theme.space5; rightMargin: Theme.space5; topMargin: Theme.space3; bottomMargin: Theme.space2 }
            contentHeight: groups.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: groups
                width: flick.width
                spacing: Theme.space4
                Label { visible: root.groups.length === 0 || root.all.length === 0; color: Theme.textMuted; text: root.view === 1 ? "Nothing done yet." : "Nothing open. Enjoy it." }
                Repeater {
                    model: root.groups
                    Column {
                        id: group
                        required property var modelData
                        width: groups.width
                        Label { visible: text !== ""; bottomPadding: Theme.space1; textStyle: "aside"; color: group.modelData.title === "Overdue" ? Theme.error : Theme.textMuted; text: group.modelData.title }
                        Repeater {
                            model: group.modelData.todos
                            StrixAppTodo {
                                required property var modelData
                                width: groups.width
                                app: root.app
                                todo: modelData
                                done: root.view === 1
                                removable: true
                                onTicked: on => { if (on) root.leave(modelData, { status: "done" }, "Done:"); else root.store.change(modelData.key, { status: "open" }, () => root.store.loadDone()) }
                                onRemoved: root.leave(modelData, null, "Deleted")
                            }
                        }
                    }
                }
            }
        }
        UndoLine { id: undo; active: root.shown; field: field.field; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space3 } }
    }
}
