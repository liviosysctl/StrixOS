// A project: what its staff are told, its files and its chats. It is a folder in the repository
// Projects on Forgejo, so everything here is a plain file there.
import QtQuick
import Strix
import qs

Item {
    id: root

    required property var app
    readonly property var project: app.store.project

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: all.implicitHeight + Theme.space7
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: all
            x: Theme.space7
            y: Theme.space6
            width: flick.width - 2 * x
            spacing: Theme.space5

            Item {
                width: parent.width
                height: 42
                Label { id: name; anchors.verticalCenter: parent.verticalCenter; textStyle: "title-lg"; font.pixelSize: 38; lineHeight: 42; text: root.project.name }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: Theme.space1
                    Repeater { model: root.project.staff; StaffMark { required property string modelData; who: modelData; size: 30 } }
                }
            }
            ChatField { width: parent.width; app: root.app }

            Row {
                width: parent.width
                spacing: Theme.space7
                Column {
                    id: left
                    width: (parent.width - parent.spacing) * 0.54
                    Label { textStyle: "heading"; bottomPadding: Theme.space2; text: "Chats" }
                    Repeater {
                        model: root.project.talks
                        Item {
                            required property var modelData
                            width: left.width
                            height: 48
                            Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                            StaffMark { id: face; anchors.verticalCenter: parent.verticalCenter; who: modelData.who; size: 26 }
                            Label { anchors { left: face.right; leftMargin: Theme.space3; right: when.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; font.pixelSize: 14; text: modelData.title }
                            Label { id: when; anchors { right: parent.right; verticalCenter: parent.verticalCenter } textStyle: "caption"; color: Theme.textFaint; text: modelData.when }
                        }
                    }
                }
                Column {
                    id: right
                    width: parent.width - left.width - parent.spacing
                    Label { textStyle: "heading"; bottomPadding: Theme.space2; text: "What they are told" }
                    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                    Label { width: parent.width; topPadding: Theme.space3; bottomPadding: Theme.space6; wrapMode: Text.WordWrap; lineHeight: 20; color: Theme.textMuted; text: root.project.told }
                    Label { textStyle: "heading"; bottomPadding: Theme.space2; text: "Files" }
                    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                    Item { width: 1; height: Theme.space1 }
                    Repeater { model: root.project.files; ChatFileLine { required property var modelData; width: right.width + Theme.space2; x: -Theme.space2; file: modelData } }
                    Label { topPadding: Theme.space3; textStyle: "caption"; color: Theme.textFaint; text: root.project.path }
                }
            }
        }
    }
}
