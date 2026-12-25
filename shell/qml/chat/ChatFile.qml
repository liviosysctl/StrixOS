// A file beside the talk: what it says, its versions, and what changed in this one. It can be typed
// into, and a passage in it is marked for a remark like one in an answer.
import QtQuick
import Strix

Item {
    id: root

    required property var app
    /// { name, version, versions, text, changed, saved }
    required property var file

    Item {
        id: head
        x: Theme.space5
        width: parent.width - x - Theme.space3
        height: 56
        Label { anchors { left: parent.left; right: steps.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } elide: Text.ElideMiddle; textStyle: "heading"; text: root.file.name }
        Row {
            id: steps
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            IconButton { iconName: "chevron-left"; Accessible.name: "Version before" }
            Label { anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; text: root.file.version + " of " + root.file.versions }
            IconButton { iconName: "chevron-right"; enabled: root.file.version < root.file.versions; Accessible.name: "Version after" }
            Item { width: Theme.space2; height: 1 }
            IconButton { id: take; iconName: "copy"; Accessible.name: "Copy"; ToolTip { text: "Copy"; visible: take.hovered } }
            IconButton { id: save; iconName: "download"; Accessible.name: "Save"; ToolTip { text: "Save to Downloads"; visible: save.hovered } }
            IconButton { iconName: "x"; Accessible.name: "Close the file"; onClicked: root.app.file = null }
        }
    }
    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: foot.top }
        contentHeight: text.implicitHeight + 2 * Theme.space4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ChatText {
            id: text
            x: Theme.space5
            y: Theme.space2
            width: Math.min(flick.width - 2 * x, 620)
            source: root.file.text
            remarks: root.file.remarks || []
        }
    }
    Item {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.space5; rightMargin: Theme.space5 }
        height: 48
        Label { anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; text: root.file.changed }
        Button { anchors { right: parent.right; verticalCenter: parent.verticalCenter } variant: "quiet"; text: "Show changes" }
    }
}
