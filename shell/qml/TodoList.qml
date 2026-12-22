// The to-dos one under the other, scrolling when there are more than fit. Ticked or deleted with the
// keys, the next row takes the focus: several in a row are done without going back to the list each
// time. The list itself changes nothing: whoever has the to-dos takes them out of `todos`.
//   TodoList {
//       todos: root.todos                     (each with a `key` of its own, else as TodoRow)
//       removable: true
//       onTicked: (todo, on) => root.setDone(todo, on)
//       onRemoved: todo => root.remove(todo)
//   }
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    property var todos: []
    /// What scrolls
    readonly property alias view: scroll
    /// The done ones
    property bool done: false
    property bool removable: false
    /// What stands there while there is none
    property string empty: "Nothing open."
    property var when: iso => Qt.formatDateTime(new Date(iso), "ddd d MMM")

    signal ticked(var todo, bool done)
    signal removed(var todo)

    /// Hands the keys on before the row at `index` leaves: to the one that moves up, or the last
    function follow(index) {
        const next = rows.itemAt(index + 1) || rows.itemAt(index - 1)
        if (next) next.hold()
    }
    /// Scrolls to a row the keys went to
    function reveal(item) {
        const end = item.y + item.height + 2 * Theme.space1
        if (item.y < scroll.contentY) scroll.contentY = item.y
        else if (end > scroll.contentY + scroll.height) scroll.contentY = end - scroll.height
    }

    // As much wider than the list as the ring of the focus stands out of a tick
    Flickable {
        id: scroll
        anchors { fill: parent; margins: -Theme.space1 }
        contentHeight: column.implicitHeight + 2 * Theme.space1
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            x: Theme.space1
            y: Theme.space1
            width: root.width
            spacing: Theme.space2
            Label {
                visible: root.todos.length === 0
                textStyle: "body"
                color: Theme.textMuted
                text: root.empty
            }
            Repeater {
                id: rows
                // Only what is new is made: a list that is read again keeps its place and its focus
                model: ScriptModel { values: root.todos; objectProp: "key" }
                TodoRow {
                    id: row
                    required property var modelData
                    required property int index
                    width: column.width
                    todo: modelData
                    done: root.done
                    removable: root.removable
                    when: root.when
                    onHeldChanged: if (held) root.reveal(row)
                    onTicked: on => { if (held) root.follow(index); root.ticked(modelData, on) }
                    onRemoved: { if (held) root.follow(index); root.removed(modelData) }
                }
            }
        }
    }
}
