// The window of the chat: the staff, the projects and the talks at the left, what is open beside
// them, and at the right a file the staff made or the screen of the one who works.
import QtQuick
import Strix

Stage {
    id: root

    required property var app
    readonly property var store: app.store
    /// A file takes its share; without room for both the talk gives way
    readonly property real share: root.app.file ? Math.round(room.width * (root.store.screen ? 0.56 : 0.5)) : 0

    ChatSide {
        id: side
        x: Theme.space3
        y: Theme.space3
        width: 248
        height: parent.height - 2 * Theme.space3
        app: root.app
    }

    Item {
        id: room
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom }

        Loader {
            width: room.width - root.share
            height: parent.height
            sourceComponent: ({ talk: talk, project: project, "new": first })[root.app.view]
        }
        Rectangle {
            visible: root.share > 0
            x: room.width - root.share
            y: Theme.space4
            width: Theme.lineHair
            height: parent.height - 2 * y
            color: Theme.border
        }
        Loader {
            active: root.share > 0
            x: room.width - root.share + Theme.lineHair
            width: root.share - Theme.lineHair
            height: parent.height
            sourceComponent: root.store.screen ? screen : file
        }
    }
    Component { id: talk; ChatTalk { app: root.app } }
    Component { id: project; ChatProject { app: root.app } }
    Component { id: first; ChatFirst { app: root.app } }
    Component { id: file; ChatFile { app: root.app; file: root.app.file } }
    Component { id: screen; ChatScreen { app: root.app } }
}
