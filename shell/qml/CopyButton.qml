// Copies a text of the shell that cannot be marked with the pointer: an answer, a note, a message. It
// shows while the pointer or the keys are at what it copies, and turns to a check once it has.
//   HoverHandler { id: over }
//   CopyButton { copies: message.text; near: over.hovered }
import QtQuick
import Quickshell
import Strix

IconButton {
    id: root

    property string copies
    /// The pointer is on what it copies
    property bool near: false
    property bool copied: false

    iconName: root.copied ? "check" : "copy"
    Accessible.name: root.copied ? "Copied" : "Copy"
    checked: root.copied
    opacity: root.near || root.hovered || root.visualFocus || root.copied ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    onClicked: {
        Quickshell.execDetached(["wl-copy", "--", root.copies])
        Sounds.play("copy")
        root.copied = true
        rest.restart()
    }
    Timer { id: rest; interval: 1500; onTriggered: root.copied = false }
    Hint { of: root; text: root.copied ? "Copied" : "Copy" }
}
