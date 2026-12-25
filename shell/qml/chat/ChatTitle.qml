// A heading over a list in the chat, with a hair line under it and room for one symbol at its right.
import QtQuick
import Strix

Item {
    id: root

    property string text
    default property alias acts: extra.data
    implicitHeight: 34
    Label { anchors { left: parent.left; verticalCenter: parent.verticalCenter; verticalCenterOffset: -2 } textStyle: "heading"; text: root.text }
    Row { id: extra; anchors { right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: -2 } }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.border }
}
