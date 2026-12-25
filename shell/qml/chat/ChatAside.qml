// A question on the side: a talk of its own beside the one it was asked in. It knows what was said
// there and changes nothing in it.
import QtQuick
import Strix

ChatPanel {
    id: root

    required property var session
    readonly property alias pane: talk
    title: root.session.title || "On the side"
    acts: [ChatAct { iconName: "arrow-up-right"; says: "Go on with it alone"; enabled: root.session.talk !== ""; onClicked: { const s = root.session; root.app.go("talk"); root.app.session = s } }]
    ChatTalk { id: talk; anchors { fill: parent; leftMargin: -root.inset } app: root.app; session: root.session; beside: true }
}
