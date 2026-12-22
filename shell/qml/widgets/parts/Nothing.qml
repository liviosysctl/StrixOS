// What a widget says when there is nothing to show: a sign, a line that tells what that means and,
// where something can be done about it, the button for it. It stands where the figures of the
// neighbours stand, not in the middle of an empty plate.
import QtQuick
import Strix

Item {
    id: root

    property string iconName
    property string title
    property string text
    property string action
    signal triggered()

    anchors.fill: parent

    Glyph { id: sign; name: root.iconName; size: 24; color: Theme.textMuted }
    Column {
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Theme.space1
        Label { id: name; width: parent.width; text: root.title; textStyle: "heading"; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
        Label {
            width: parent.width
            visible: root.text !== ""
            text: root.text
            textStyle: "caption"
            color: Theme.textMuted
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            maximumLineCount: Math.max(1, Math.floor((root.height - 24 - Theme.space2 - name.height - Theme.space1 - (button.visible ? Theme.control + Theme.space3 : 0)) / 16))
        }
        Item { width: 1; height: Theme.space1; visible: button.visible }
        Button { id: button; visible: root.action !== ""; text: root.action; onClicked: root.triggered() }
    }
}
