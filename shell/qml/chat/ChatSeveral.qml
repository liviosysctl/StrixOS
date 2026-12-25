// The place after the last face: a talk with several of them. While they are chosen it is on.
import QtQuick
import QtQuick.Templates as T
import Strix

T.AbstractButton {
    id: root

    property bool on: false
    implicitWidth: 56
    implicitHeight: 62
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: "A chat with several of them"
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    contentItem: Item {
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 3
            width: 38
            height: 38
            radius: Theme.radiusSm
            color: root.hovered ? Theme.surfaceRaised : "transparent"
            border { width: root.on ? Theme.lineBold : Theme.lineHair; color: root.on ? Theme.accent : Theme.borderStrong }
            // Two, since the plus turns under the pointer and the check would keep the turn
            Icon { visible: !root.on; anchors.centerIn: parent; name: "plus"; hovered: root.hovered }
            Icon { visible: root.on; anchors.centerIn: parent; name: "check"; color: Theme.text }
        }
        Label { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom } textStyle: "micro"; color: root.hovered || root.on ? Theme.text : Theme.textMuted; text: "Several" }
    }
    background: Item { FocusRing { target: root; anchors.margins: -1 } }
}
