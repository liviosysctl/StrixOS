// One of the staff by its face, with what one has to know about it: it works (a line runs under the
// face), it waits for a yes (how many times), it paused (dimmed, with the sign).
import QtQuick
import QtQuick.Templates as T
import Strix
import ".."

T.AbstractButton {
    id: root

    /// A member of the staff (docs/talks.md)
    required property var one
    property bool chosen: false
    readonly property bool working: root.one.state === "working"
    readonly property bool paused: root.one.state === "paused"
    readonly property int waiting: root.one.waiting || 0

    implicitWidth: 56
    implicitHeight: 62
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: Staff.name(root.one.id) + (root.waiting > 0 ? ", waits for you" : root.working ? ", working" : root.paused ? ", paused" : "")
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    contentItem: Item {
        StaffMark {
            id: face
            anchors.horizontalCenter: parent.horizontalCenter
            y: 3
            who: root.one.id
            size: 38
            opacity: root.paused ? Theme.dimDisabled : 1
        }
        // The one that is open stands in the accent; the hair line of the mark stays the others'
        Rectangle {
            visible: root.chosen
            anchors { fill: face; margins: -3 }
            radius: Theme.radiusMd
            color: "transparent"
            border { width: Theme.lineBold; color: Theme.accent }
        }
        Icon { visible: root.paused; anchors.centerIn: face; name: "pause"; color: Theme.text }
        Rectangle {
            visible: root.waiting > 0
            anchors { horizontalCenter: face.right; verticalCenter: face.top; verticalCenterOffset: 3 }
            width: Theme.icon
            height: Theme.icon
            radius: width / 2
            color: Theme.accent
            Label { anchors.fill: parent; horizontalAlignment: Text.AlignHCenter; textStyle: "micro"; font.weight: Font.DemiBold; color: Theme.inkOnAccent; text: root.waiting || "" }
        }
        ProgressBar {
            visible: root.working
            anchors { left: face.left; right: face.right; top: face.bottom; topMargin: root.chosen ? 4 : 1 }
            indeterminate: visible
        }
        Label {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            textStyle: "micro"
            font.weight: root.chosen ? Font.DemiBold : Font.Medium
            color: root.chosen || root.hovered ? Theme.text : Theme.textMuted
            text: Staff.name(root.one.id).split(" ")[0]
        }
    }
    background: Item { FocusRing { target: root; anchors.margins: -1 } }
}
