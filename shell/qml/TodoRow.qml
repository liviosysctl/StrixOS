// One to-do of a list (StrixAppTodo): the tick, what it is, when it is due, who of the staff filed it,
// and where it may be deleted, the bin.
//   TodoRow { width: 400; todo: modelData; removable: true; onTicked: on => …; onRemoved: … }
import QtQuick
import Strix
import "ApDue.js" as Due

Item {
    id: root

    /// The item of the backend: key, title, due, list, created_by
    required property var todo
    /// It stands in the list of the done ones
    property bool done: false
    /// A bin at the right
    property bool removable: false
    /// How its date is written
    property var when: iso => Qt.formatDateTime(new Date(iso), "ddd d MMM")

    signal ticked(bool done)
    signal removed()

    readonly property bool late: !root.done && Due.overdue(root.todo.due, new Date())
    /// Its hour was today: then the hour says since when, not the day
    readonly property bool today: !!root.todo.due && new Date(root.todo.due).toDateString() === new Date().toDateString()
    /// The keys are in this row, not only a click
    readonly property bool held: tick.visualFocus || bin.visualFocus
    function hold() { tick.forceActiveFocus(Qt.TabFocusReason) }

    height: Math.max(texts.implicitHeight, root.removable ? bin.height : tick.height)

    HoverHandler { id: hover }
    CheckBox {
        id: tick
        anchors.verticalCenter: parent.verticalCenter
        focusPolicy: Qt.StrongFocus
        checked: root.done
        onToggled: root.ticked(checked)
    }
    Column {
        id: texts
        anchors { left: tick.right; right: root.removable ? bin.left : parent.right; leftMargin: Theme.space2; rightMargin: root.removable ? Theme.space2 : 0; verticalCenter: parent.verticalCenter }
        Label {
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "body"
            color: root.done ? Theme.textMuted : Theme.text
            text: root.todo.title
        }
        // Only the date turns to the colour of an error, and it says so in words too
        Flow {
            width: parent.width
            spacing: Theme.space3
            Label {
                visible: !!root.todo.due
                textStyle: "caption"
                color: root.late ? Theme.error : Theme.textFaint
                text: !root.todo.due ? "" : !root.late ? "due " + root.when(root.todo.due) : "overdue since " + (root.today ? Qt.formatTime(new Date(root.todo.due), "hh:mm") : root.when(root.todo.due))
            }
            Label { visible: text !== ""; textStyle: "caption"; color: Theme.textFaint; text: root.todo.list || "" }
            Label { textStyle: "caption"; color: Theme.textFaint; text: root.todo.key || "" }
        }
        StaffByline { who: Staff.writer(root.todo.created_by || "") }
    }
    IconButton {
        id: bin
        visible: root.removable
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        iconName: "trash-2"
        Accessible.name: "Delete"
        onClicked: root.removed()
        Hint { of: bin; text: "Delete" }
    }
}
