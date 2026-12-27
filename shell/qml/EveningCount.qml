// "Turns off in 42 seconds" and what keeps the desktop on, on its card and on the lock screen.
import QtQuick
import Strix

Column {
    id: root

    /// The side its lines begin at
    property int side: Text.AlignLeft
    /// The colour of the second line
    property color quiet: Theme.textMuted
    /// What was counted last stays to be read while it fades
    property int seconds: 0
    Connections {
        target: PhoneLink
        function onTurnsOffInChanged() { root.keep() }
    }
    Component.onCompleted: root.keep()
    function keep() { if (PhoneLink.turnsOffIn >= 0) root.seconds = PhoneLink.turnsOffIn }

    // As wide with every figure: the lines stand still while it counts
    width: 320
    spacing: Theme.space1

    Label {
        width: parent.width
        horizontalAlignment: root.side
        textStyle: "title"
        color: Theme.text
        text: "Turns off in " + root.seconds + (root.seconds === 1 ? " second" : " seconds")
    }
    Label { width: parent.width; horizontalAlignment: root.side; color: root.quiet; text: "Any key keeps it on" }
}
