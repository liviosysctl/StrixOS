// What was done for an answer, in one line; pressed, every step with how long it took.
import QtQuick
import Strix

Column {
    id: root

    /// [{ text, took }]
    property var steps: []
    property string took: ""
    property bool open: false
    property bool running: false
    spacing: Theme.space1

    Item {
        width: line.implicitWidth
        height: 20
        Row {
            id: line
            spacing: Theme.space1
            Icon { anchors.verticalCenter: parent.verticalCenter; size: 14; name: root.open ? "chevron-down" : "chevron-right"; color: Theme.textFaint; hovered: over.hovered }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                color: over.hovered ? Theme.text : Theme.textMuted
                text: root.running ? root.steps[root.steps.length - 1].text : root.steps.length + (root.steps.length === 1 ? " step in " : " steps in ") + root.took
            }
        }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: root.open = !root.open }
    }
    Column {
        visible: root.open
        x: 18
        width: parent.width - x
        Repeater {
            model: root.open ? root.steps : []
            Item {
                required property var modelData
                width: parent.width
                height: 22
                Label { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 60; elide: Text.ElideRight; color: Theme.textMuted; text: modelData.text }
                Label { anchors { right: parent.right; verticalCenter: parent.verticalCenter } textStyle: "caption"; color: Theme.textFaint; text: modelData.took }
            }
        }
    }
}
