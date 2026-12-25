// A talk in the list at the left: whose it is, what it is about, when it was last written in. One with
// something new in it stands in the full colour; one that waits for a yes or works says so.
import QtQuick
import Strix
import ".."
import "ChatLists.js" as Lists

ListRow {
    id: root

    /// docs/talks.md; `found` is a piece of the text with what was searched for
    required property var talk
    property string sought: ""
    /// Without the face, where all are of the same one
    property bool plain: false
    readonly property bool aside: !!root.talk.parent
    readonly property string found: Lists.excerpt(root.talk.found, root.sought)
    signal menued(real x, real y)

    text: root.talk.title || "New chat"
    implicitHeight: root.found !== "" ? 48 : Theme.control
    leftPadding: Theme.space2 + (root.aside && root.found === "" ? Theme.space4 : 0)
    Accessible.name: root.text + (root.talk.state === "waiting" ? ", waits for you" : root.talk.unread ? ", new" : "")
    Keys.onMenuPressed: root.menued(root.width / 2, root.height)
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => root.menued(point.position.x, point.position.y) }

    contentItem: Item {
        StaffMark { id: face; visible: !root.plain; y: root.found !== "" ? 5 : (parent.height - height) / 2; who: root.talk.who[0] || "glados"; size: Theme.icon }
        Label {
            id: title
            anchors { left: root.plain ? parent.left : face.right; leftMargin: root.plain ? 0 : Theme.space2; right: end.left; rightMargin: Theme.space2 }
            height: root.found !== "" ? 26 : parent.height
            elide: Text.ElideRight
            color: root.selected || root.hovered || root.talk.unread || root.talk.state === "waiting" ? Theme.text : Theme.textMuted
            font.weight: root.talk.unread ? Font.DemiBold : Font.Normal
            text: root.text
        }
        Row {
            id: end
            anchors { right: parent.right; verticalCenter: title.verticalCenter }
            spacing: Theme.space1
            Icon { visible: root.talk.private === true; anchors.verticalCenter: parent.verticalCenter; size: 12; name: "lock"; color: Theme.textFaint }
            Icon { visible: root.talk.pinned === true; anchors.verticalCenter: parent.verticalCenter; size: 12; name: "pin"; color: Theme.textFaint }
            Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "caption"; color: root.talk.state === "waiting" ? Theme.accentText : Theme.textFaint; text: root.talk.state === "waiting" ? "waits" : root.talk.state === "working" ? "works" : Lists.when(root.talk.updated_at) }
        }
        Label { visible: root.found !== ""; anchors { left: title.left; right: parent.right; top: title.bottom; topMargin: -2 } elide: Text.ElideRight; textStyle: "caption"; color: Theme.textFaint; text: root.found }
    }
}
