// One of the staff has cost what Livio set for a day: it waits here until he says go on.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

Item {
    id: root

    /// A member of the staff that paused
    required property var one
    signal goOn()
    height: 40
    StaffMark { id: face; anchors.verticalCenter: parent.verticalCenter; who: root.one.id; size: 26 }
    Label {
        anchors { left: face.right; leftMargin: Theme.space3; right: go.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        text: Staff.name(root.one.id) + " paused at " + Lists.francs(root.one.cost) + " today. " + (root.one.left || "").replace(/([^.?])$/, "$1.")
    }
    Button { id: go; anchors { right: parent.right; verticalCenter: parent.verticalCenter } iconName: "play"; text: "Go on"; Accessible.name: "Go on, for another 7 francs"; onClicked: root.goOn() }
}
