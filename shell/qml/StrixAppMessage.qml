// What the homelab reported, in the Strix app: when, its words, the plain facts under them, and what
// can be done with it.
import QtQuick
import Strix

Column {
    id: root

    required property var app
    required property var message
    /// Only the words, a line of facts
    property bool brief: false
    readonly property bool read: !!message.acked_at
    /// What is wrong now; the two names after `alarm` stand in messages from before 26.12.2026
    readonly property bool alarm: ["alarm", "anger", "turrets"].indexOf(message.channel) >= 0

    opacity: read ? 0.7 : 1
    spacing: 2
    Row {
        spacing: Theme.space3
        Label { textStyle: "caption"; color: root.alarm ? Theme.error : Theme.textMuted; text: "Homelab" }
        Label { textStyle: "caption"; color: Theme.textFaint; text: root.app.store.ago(root.message.created_at) }
    }
    Label { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: root.brief ? 3 : 20; elide: Text.ElideRight; text: root.message.text }
    Label { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: root.brief ? 1 : 20; elide: Text.ElideRight; textStyle: "caption"; color: Theme.textMuted; text: root.message.detail || "" }
    // The words of the button under the words of the message
    Button { visible: !root.read; x: -Theme.space3; variant: "quiet"; text: "Mark as read"; onClicked: root.app.store.ack(root.message.id) }
}
