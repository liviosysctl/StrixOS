// One of the staff in the list at the left: the face, the name, and what one has to know about it.
// It works: a line runs under the face. It waits for a yes: how many times. It paused: dimmed.
import QtQuick
import QtQuick.Templates as T
import Strix
import qs

T.AbstractButton {
    id: root

    /// { id, name, working, waiting, paused }
    required property var one
    property bool chosen: false

    implicitWidth: 56
    implicitHeight: 62
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.name: Staff.name(one.id) + (one.waiting > 0 ? ", waits for you" : one.working ? ", working" : one.paused ? ", paused" : "")
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    contentItem: Item {
        StaffMark {
            id: face
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2
            who: root.one.id
            size: 38
            opacity: root.one.paused ? Theme.dimDisabled : 1
        }
        // The one that is open stands in the accent; the hair line of the mark stays the others'
        Rectangle {
            visible: root.chosen
            anchors { fill: face; margins: -3 }
            radius: Theme.radiusMd
            color: "transparent"
            border { width: Theme.lineBold; color: Theme.accent }
        }
        Icon { visible: root.one.paused === true; anchors.centerIn: face; name: "pause"; color: Theme.text }
        Rectangle {
            visible: (root.one.waiting || 0) > 0
            anchors { horizontalCenter: face.right; verticalCenter: face.top }
            width: Theme.mark - 2
            height: width
            radius: width / 2
            color: Theme.accent
            Label { anchors.centerIn: parent; textStyle: "micro"; font.weight: Font.DemiBold; color: Theme.inkOnAccent; text: root.one.waiting || "" }
        }
        ProgressBar {
            visible: root.one.working === true
            anchors { left: face.left; right: face.right; top: face.bottom; topMargin: 1 }
            indeterminate: true
        }
        Label {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            textStyle: "micro"
            font.weight: root.chosen ? Font.DemiBold : Font.Medium
            color: root.chosen || root.hovered ? Theme.text : Theme.textMuted
            text: root.one.name
        }
    }
    background: Item { FocusRing { target: root } }
}
