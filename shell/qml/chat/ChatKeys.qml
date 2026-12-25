// The sheet of Ctrl ?: every key of the chat, in two columns over the window.
import QtQuick
import Strix

Rectangle {
    id: root

    /// Of ChatKeymap
    property var groups: []
    signal shut()
    color: Theme.scrim
    focus: true
    Keys.onEscapePressed: root.shut()
    MouseArea { anchors.fill: parent; onClicked: root.shut() }

    component Group: Column {
        id: group
        required property var modelData
        width: (sheet.width - 2 * Theme.space5 - Theme.space6) / 2
        Label { textStyle: "heading"; bottomPadding: Theme.space1; text: group.modelData.name }
        Repeater {
            model: group.modelData.keys
            Item {
                id: line
                required property var modelData
                width: group.width
                height: 26
                Label { anchors { left: parent.left; right: caps.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; color: Theme.textMuted; text: line.modelData.text }
                KeyCaps { id: caps; anchors { right: parent.right; verticalCenter: parent.verticalCenter } keys: line.modelData.keys }
            }
        }
    }
    // look: plate because it lies over the window while one looks for a key, and Escape takes it away
    Surface {
        id: sheet
        anchors.centerIn: parent
        width: Math.min(root.width - 2 * Theme.space5, 860)
        height: Math.min(root.height - 2 * Theme.space5, both.implicitHeight + 2 * Theme.space5)
        Rectangle { anchors.fill: parent; radius: sheet.radius; color: Theme.surface }
        MouseArea { anchors.fill: parent }
        Flickable {
            anchors { fill: parent; margins: Theme.space5 }
            contentHeight: both.implicitHeight
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            Row {
                id: both
                spacing: Theme.space6
                Column { spacing: Theme.space5; Repeater { model: root.groups.slice(0, 2); Group {} } }
                Column { spacing: Theme.space5; Repeater { model: root.groups.slice(2); Group {} } }
            }
        }
    }
}
