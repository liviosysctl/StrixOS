// What stands beside a talk: a head with its name and what can be done with it, the way to close it,
// and the room under it.
//   ChatPanel { app: root.app; title: "Files"; acts: [ChatAct { … }]; Flickable { … } }
import QtQuick
import Strix

Item {
    id: root

    required property var app
    property string title
    property alias acts: extra.data
    default property alias content: room.data
    readonly property real inset: Theme.space5

    /// The keys go to the first thing in it
    function enter() {
        const first = room.nextItemInFocusChain(true)
        for (let p = first; p; p = p.parent) if (p === room) { first.forceActiveFocus(Qt.TabFocusReason); return }
    }

    Item {
        id: head
        x: root.inset
        width: parent.width - x - Theme.space3
        height: 56
        Label { anchors { left: parent.left; right: extra.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } elide: Text.ElideMiddle; textStyle: "heading"; text: root.title }
        Row { id: extra; anchors { right: shut.left; verticalCenter: parent.verticalCenter } }
        ChatAct { id: shut; anchors { right: parent.right; verticalCenter: parent.verticalCenter } iconName: "x"; says: "Close"; keys: "Escape"; onClicked: root.app.back() }
    }
    Item {
        id: room
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: root.inset }
    }
}
