// A key and what it does, to be read: a line of the cheat sheet and of the welcome. HotkeyRow in
// StrixUI is the same line in Settings, where the keys are changed and a button stands behind them;
// here the words have that room, and what is still too long for one line goes on in a second.
//   KeyLine { width: 320; action: "Overview"; target: "Every workspace and its windows"; keys: "Super O" }
import QtQuick
import Strix

Item {
    id: root

    property string action
    /// What it acts on, small under it; left out where the action says it already
    property string target
    property string keys

    readonly property bool said: root.target === ""
        || (" " + root.action + " ").toLowerCase().indexOf(" " + root.target.toLowerCase() + " ") >= 0

    implicitWidth: 560
    implicitHeight: Math.max(Theme.control + Theme.space3, words.implicitHeight + Theme.space2)

    // Under the pointer its keys go down one after the other, as they are pressed
    HoverHandler { onHoveredChanged: if (hovered) caps.strike() }
    Echo {}

    Column {
        id: words
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - caps.width - Theme.space3
        Label { width: parent.width; text: root.action; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
        Label {
            visible: !root.said
            width: parent.width
            text: root.target
            textStyle: "caption"
            color: Theme.textMuted
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }
    KeyCaps { id: caps; keys: root.keys; anchors { right: parent.right; verticalCenter: parent.verticalCenter } }

    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.border }
}
