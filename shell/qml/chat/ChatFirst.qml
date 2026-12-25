// A new chat: with whom, what that one is there for, and the field. No greeting: the face, the job
// and what is still open between the two say more.
import QtQuick
import Strix
import qs

Item {
    id: root

    required property var app
    readonly property var store: app.store
    readonly property string who: store.who[0]

    Column {
        id: all
        anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -Theme.space5 }
        width: Math.min(640, root.width - 2 * Theme.space7)
        spacing: Theme.space5
        Row {
            spacing: Theme.space5
            StaffMark { who: root.who; size: 116 }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: all.width - 116 - Theme.space5
                spacing: Theme.space1
                Label { textStyle: "title-lg"; font.pixelSize: 38; lineHeight: 42; text: Staff.name(root.who) }
                Label { width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 14; lineHeight: 20; color: Theme.textMuted; text: root.store.job }
            }
        }
        ChatField { width: parent.width; app: root.app }
        Column {
            width: parent.width
            Repeater {
                model: root.store.open
                ListRow { required property var modelData; width: parent.width; text: modelData.title; detail: modelData.when; iconName: "message-square" }
            }
        }
    }
}
