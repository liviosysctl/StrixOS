// What was done for an answer, in one line; pressed, every step with how long it took. While it is
// being done the line says the step it is at.
import QtQuick
import QtQuick.Templates as T
import Strix
import "ChatLists.js" as Lists

Column {
    id: root

    /// [{ text, took, ok }]
    property var steps: []
    property real took: 0
    property bool open: false
    property bool running: false
    signal toggled()
    spacing: Theme.space1

    T.AbstractButton {
        id: line
        implicitWidth: said.implicitWidth
        implicitHeight: 22
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        enabled: root.steps.length > 0
        Accessible.name: words.text
        onClicked: root.toggled()
        HoverHandler { cursorShape: line.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        background: Item { FocusRing { target: line } }
        contentItem: Row {
            id: said
            spacing: Theme.space1
            Icon { visible: line.enabled; anchors.verticalCenter: parent.verticalCenter; size: 14; name: root.open ? "chevron-down" : "chevron-right"; color: Theme.textFaint; hovered: line.hovered }
            Label {
                id: words
                anchors.verticalCenter: parent.verticalCenter
                color: line.hovered ? Theme.text : Theme.textMuted
                text: root.running ? (root.steps.length > 0 ? root.steps[root.steps.length - 1].text : "Reading") : Lists.work(root.steps, root.took)
            }
        }
    }
    Column {
        visible: root.open
        x: 18
        width: parent.width - x
        Repeater {
            model: root.open ? root.steps : []
            Item {
                id: step
                required property var modelData
                width: parent.width
                height: Math.max(22, what.implicitHeight + 4)
                Label { id: what; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 72; wrapMode: Text.WordWrap; color: Theme.textMuted; text: step.modelData.text }
                Label { anchors { right: parent.right; verticalCenter: parent.verticalCenter } textStyle: "caption"; color: step.modelData.ok === false ? Theme.error : Theme.textFaint; text: step.modelData.ok === false ? "Failed" : Lists.took(step.modelData.took) }
            }
        }
    }
}
