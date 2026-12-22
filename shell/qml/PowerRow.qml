// The line under the password on the lock screen and at the login: at the left a word about Caps
// Lock while it is on, at the right sleep, restart and shut down. The name of the symbol under the
// pointer stands beside them, and so does the question of the two that ask (PowerAsk): nothing
// moves, and the second click falls where the first did. No Hint: a lock screen has no windows
// beside it. Enter answers the question while nothing is typed, a password always goes in; Escape
// takes it back. The buttons leave the keys with the field.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    required property PowerAsk ask
    /// Something is typed: Enter means the password
    property bool typed: false
    property bool capsLock: false

    readonly property Item pointed: [sleep, again, off].find(b => b.hovered) || null
    readonly property string words: root.ask.asking === "restart" ? "Restart now?"
        : root.ask.asking === "shut-down" ? "Shut down now?" : root.pointed ? root.pointed.name : ""

    implicitHeight: Theme.control

    // Typing takes the question back, and so does sending the password: the next Enter is no answer
    onTypedChanged: root.ask.no()

    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: root.ask.asking !== "" && !root.typed
        autoRepeat: false
        onActivated: root.ask.yes()
    }
    Shortcut {
        sequence: "Escape"
        enabled: root.ask.asking !== ""
        onActivated: root.ask.no()
    }

    component Way: IconButton {
        id: way
        property string name
        property string what
        focusPolicy: Qt.NoFocus
        Accessible.name: way.name
        onClicked: way.what !== "" ? root.ask.pressed(way.what) : root.ask.no()
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusMd
            color: Theme.error
            opacity: way.what !== "" && root.ask.asking === way.what ? 0.3 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        }
    }

    Label {
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        textStyle: "caption"
        color: Theme.warning
        text: "Caps Lock is on"
        opacity: root.capsLock ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    }
    Label {
        anchors { right: ways.left; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
        textStyle: "caption"
        color: root.ask.asking !== "" ? Theme.text : Theme.textMuted
        text: root.words
    }
    Row {
        id: ways
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Theme.space1
        Way { id: sleep; name: "Suspend"; iconName: "moon"; onClicked: Quickshell.execDetached(["systemctl", "suspend"]) }
        Way { id: again; name: "Restart"; iconName: "rotate-cw"; what: "restart" }
        Way { id: off; name: "Shut down"; iconName: "power"; danger: true; what: "shut-down" }
    }
}
