// The right half of the Strix window (Planner): the to-dos, open or done, with the field for a new
// one and the line that brings back what was just ticked or deleted.
import QtQuick
import Strix

Surface {
    id: root

    /// Planner: todoView, todos, error, addTodo, setDone, removeTodo
    required property var app
    readonly property alias field: entry
    readonly property alias undo: line
    function giveBack(text) { if (entry.text === "") entry.text = text }

    elevation: "none"
    inset: Theme.space4

    Column {
        id: head
        x: Theme.space4
        y: Theme.space4
        width: parent.width - 2 * Theme.space4
        spacing: Theme.space3
        Label { textStyle: "title"; color: Theme.accentText; text: "To-dos" }
        Segmented {
            id: tabs
            width: parent.width
            model: ["Open", "Done"]
            onActivated: index => root.app.todoView = index
            // The buttons set the index themselves, which would end a binding written on it
            Binding { target: tabs; property: "currentIndex"; value: root.app.todoView }
        }
        TextField {
            id: entry
            width: parent.width
            visible: root.app.todoView === 0
            placeholderText: "A new to-do, \"!fri\" for a due date"
            onAccepted: { root.app.addTodo(text); text = "" }
        }
    }
    TodoList {
        anchors { top: head.bottom; bottom: line.top; left: parent.left; right: parent.right; margins: Theme.space4 }
        todos: root.app.todos
        done: root.app.todoView === 1
        removable: true
        empty: root.app.loading ? "One moment." : root.app.unread ? "The list could not be read." : root.app.todoView === 0 ? "Nothing open." : "Nothing done yet."
        onTicked: (todo, on) => root.app.setDone(todo, on)
        onRemoved: todo => root.app.removeTodo(todo)
    }
    UndoLine {
        id: line
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space4 }
        active: root.app.open
        field: entry.visible ? entry.field : null
    }
}
