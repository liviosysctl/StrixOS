// A group with nothing in it, inside its plate: what is so, and what to do about it. Quieter than
// EmptyState, which is made for a whole view.
import QtQuick
import Strix

Item {
    id: root

    property string iconName
    property string title
    property string text
    property string action
    property bool primary: false
    /// The rows that would stand here: who comes for one of them finds this instead
    property var standsFor: []
    signal triggered()

    function flash() {}

    width: parent ? parent.width : 480
    implicitHeight: words.height + 2 * Theme.space5

    Column {
        id: words
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.space5, 400)
        spacing: Theme.space1
        Icon {
            visible: root.iconName !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            name: root.iconName
            size: 24
            color: Theme.textMuted
        }
        Item { visible: root.iconName !== ""; width: 1; height: Theme.space1 }
        Label { width: parent.width; text: root.title; textStyle: "label"; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
        Label { width: parent.width; visible: root.text !== ""; text: root.text; color: Theme.textMuted; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap }
        Item { visible: root.action !== ""; width: 1; height: Theme.space2 }
        Button {
            visible: root.action !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.action
            variant: root.primary ? "primary" : "default"
            onClicked: root.triggered()
        }
    }
}
