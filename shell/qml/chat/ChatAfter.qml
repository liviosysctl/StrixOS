// What can be done with an answer: under the last one always, under the others while the pointer or
// the focus is there.
import QtQuick
import Strix
import ".."

Row {
    id: root

    required property var message
    required property var pane

    CopyButton { copies: root.message.text; near: true }
    ChatAct { iconName: "refresh-cw"; says: "Answer again"; keys: "Ctrl R"; open: models.visible; onClicked: models.popup(this, 0, height) }
    ChatAct { iconName: "check"; says: "Make a to-do of it"; onClicked: root.pane.make(root.message, "todo") }
    ChatAct { iconName: "calendar"; says: "Make an event of it"; onClicked: root.pane.make(root.message, "event") }
    ChatAct { iconName: "file"; says: "Keep it as a note"; onClicked: root.pane.make(root.message, "note") }
    ChatAct { visible: !root.pane.session.origin; iconName: "message-square"; says: "Ask something on the side"; onClicked: root.pane.app.aside(root.pane.session, root.message.number) }

    ChatPop {
        id: models
        MenuItem { text: "Again, as before"; onTriggered: root.pane.session.again(root.message.number, "") }
        MenuItem { text: "With the small model"; onTriggered: root.pane.session.again(root.message.number, "small") }
        MenuItem { text: "With the large model"; onTriggered: root.pane.session.again(root.message.number, "large") }
    }
}
