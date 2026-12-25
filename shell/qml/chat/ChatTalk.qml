// A talk: its head, the turns, and the field below them. What is read has a column of its own; the
// margin beside it holds the remarks. With a file open there is no margin: the remarks then stand
// in the field alone.
import QtQuick
import Strix

Item {
    id: root

    required property var app
    readonly property var store: app.store
    readonly property bool wide: width > 860
    readonly property real air: wide ? Theme.space7 : Theme.space5
    readonly property real column: wide ? Math.min(640, width - 2 * air - 250) : Math.min(640, width - 2 * air)

    ChatHead { id: head; app: root.app; x: root.air; width: parent.width - 2 * x + (root.wide ? Theme.space4 : 0) }

    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: field.top; bottomMargin: Theme.space3 }
        contentHeight: turns.implicitHeight + Theme.space5
        onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
        onHeightChanged: contentY = Math.max(0, contentHeight - height)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: turns
            x: root.air
            width: flick.width - x - Theme.space4
            topPadding: Theme.space3
            spacing: Theme.space5
            Repeater {
                model: root.store.turns
                ChatTurn { required property var modelData; width: turns.width; turn: modelData; app: root.app; column: root.column; margin: root.wide; several: root.store.who.length > 1 }
            }
        }
    }

    ChatField {
        id: field
        x: root.air
        width: root.column
        anchors { bottom: parent.bottom; bottomMargin: Theme.space4 }
        app: root.app
        remarks: root.store.remarks
        listed: !root.wide
    }
}
