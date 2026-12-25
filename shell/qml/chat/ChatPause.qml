// One of the staff has cost what Livio set for a day: it waits here until he says go on.
import QtQuick
import Strix
import qs

Item {
    id: root
    /// { who, cost, left }
    required property var paused
    height: 40
    StaffMark { id: face; anchors.verticalCenter: parent.verticalCenter; who: root.paused.who || "glados"; size: 26 }
    Label {
        anchors { left: face.right; leftMargin: Theme.space3; right: go.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
        elide: Text.ElideRight
        text: Staff.name(root.paused.who) + " paused at " + root.paused.cost + " today. " + (root.paused.left || "")
    }
    Button { id: go; anchors { right: parent.right; verticalCenter: parent.verticalCenter } iconName: "play"; text: "Go on" }
}
