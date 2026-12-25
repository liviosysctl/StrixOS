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
    ChatAct { iconName: "plus"; says: root.pane.session.origin ? "To-do, event or note" : "To-do, event, note or question on the side"; open: uses.visible; onClicked: uses.popup(this, 0, height) }

    ChatPop {
        id: models
        MenuItem { text: "Again, as before"; onTriggered: root.pane.session.again(root.message.number, "") }
        MenuItem { text: "With the small model"; onTriggered: root.pane.session.again(root.message.number, "small") }
        MenuItem { text: "With the large model"; onTriggered: root.pane.session.again(root.message.number, "large") }
    }
    ChatPop {
        id: uses
        MenuItem { iconName: "check"; text: "Make a to-do"; onTriggered: root.pane.make(root.message, "todo") }
        MenuItem { iconName: "calendar"; text: "Make an event"; onTriggered: root.pane.make(root.message, "event") }
        MenuItem { iconName: "file-text"; text: "Keep as a note"; onTriggered: root.pane.make(root.message, "note") }
        MenuItem { visible: !root.pane.session.origin; height: visible ? implicitHeight : 0; iconName: "message-square"; text: "Ask on the side"; onTriggered: root.pane.app.aside(root.pane.session, root.message.number) }
    }
}
