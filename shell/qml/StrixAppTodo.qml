// A to-do in the lists of the Strix app: the row every list of Strix has (TodoRow), and a click on
// its words opens it beside the list.
import QtQuick
import Strix

Item {
    id: root

    required property var app
    required property var todo
    property bool done: false
    property bool removable: false
    signal ticked(bool done)
    signal removed()

    implicitHeight: row.height + Theme.space2
    height: implicitHeight
    Rectangle {
        anchors { fill: parent; leftMargin: -Theme.space2; rightMargin: -Theme.space2 }
        radius: Theme.radiusMd
        color: root.app.item === root.todo.key ? Theme.surfaceRaised : over.hovered ? Theme.alpha(Theme.surfaceRaised, 0.6) : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
    }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: root.app.show(root.todo.key) }
    StrixAppFocus { name: root.todo.title; onPressed: root.app.show(root.todo.key) }
    TodoRow {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        todo: root.todo
        done: root.done
        removable: root.removable && (over.hovered || held)
        when: iso => root.app.store.when(iso).replace(/^(Today|Tomorrow|Yesterday)/, w => w.toLowerCase())
        onTicked: on => { if (on) Sounds.play("done"); root.ticked(on) }
        onRemoved: root.removed()
    }
}
