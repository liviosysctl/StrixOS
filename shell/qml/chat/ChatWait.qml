// What stands where something is not there yet: that it is being read, after a moment, or why it could
// not be, with the way to try again.
import QtQuick
import Strix

Item {
    id: root

    property string text: "This is being read"
    property string trouble: ""
    signal again()
    onVisibleChanged: { patience.stop(); wait.shown = false; if (visible) patience.start() }
    Component.onCompleted: if (visible) patience.start()
    Timer { id: patience; interval: 400; onTriggered: wait.shown = true }

    Label { id: wait; property bool shown: false; visible: shown && root.trouble === ""; anchors.centerIn: parent; color: Theme.textMuted; text: root.text }
    Column {
        visible: root.trouble !== ""
        anchors.centerIn: parent
        spacing: Theme.space3
        Label { width: Math.min(implicitWidth, root.width - 2 * Theme.space5); wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; text: root.trouble }
        Button { anchors.horizontalCenter: parent.horizontalCenter; text: "Try again"; onClicked: root.again() }
    }
}
