// What one of the staff said, in the Strix app: its face, its words, the plain facts under them,
// and what Livio can do with it.
import QtQuick
import Strix

Item {
    id: root

    required property var app
    required property var message
    /// Only the words, a line of facts
    property bool brief: false
    readonly property bool read: !!message.acked_at

    implicitHeight: Math.max(face.height, words.implicitHeight)
    height: implicitHeight
    opacity: read ? 0.7 : 1
    StaffMark { id: face; who: root.message.channel; size: 30 }
    Column {
        id: words
        x: face.width + Theme.space3
        width: parent.width - x
        spacing: 2
        Row {
            spacing: Theme.space3
            Label {
                textStyle: "caption"
                color: root.message.channel === "anger" || root.message.channel === "turrets" ? Theme.error : Theme.textMuted
                text: Staff.names[root.message.channel] || root.message.channel
            }
            Label { textStyle: "caption"; color: Theme.textFaint; text: root.app.store.ago(root.message.created_at) }
        }
        Label { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: root.brief ? 3 : 20; elide: Text.ElideRight; text: root.message.text }
        Label { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: root.brief ? 1 : 20; elide: Text.ElideRight; textStyle: "caption"; color: Theme.textMuted; text: root.message.detail || "" }
        Row {
            visible: !root.read
            // The words of the buttons under the words of the message
            x: -Theme.space3
            Button { variant: "quiet"; text: "Mark as read"; onClicked: root.app.store.ack(root.message.id) }
            Button { variant: "quiet"; text: "Answer"; onClicked: { root.app.go("glados"); root.app.answer(root.message) } }
        }
    }
}
