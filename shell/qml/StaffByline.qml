// Under a thing one of the staff made: its face, small, and its name, as the caption of the
// line. Takes no room when `who` is empty (Livio or a program outside the staff made it).
//   StaffByline { who: Staff.writer(item.created_by) }
import QtQuick
import Strix

Row {
    id: root

    property string who: ""
    property string verb: "Filed by"

    visible: who !== ""
    spacing: Theme.space1
    topPadding: 2

    StaffMark { who: root.who || "glados"; size: 16; anchors.verticalCenter: parent.verticalCenter }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        textStyle: "caption"
        color: Theme.textFaint
        text: root.verb + " " + Staff.name(root.who)
    }
}
