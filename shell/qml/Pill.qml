// What was just done, in a word or two at the bottom of the screen (VolumeOsd): for what answers with
// nothing to be seen, a switch flicked with a key or something that went to the clipboard.
//   Pill.say("bell-off", "Do not disturb is on")
// A drawing of the distro (Drawing) can stand there instead, larger; the symbol is for a theme
// that has none.
//   Pill.say("coffee", "Staying awake", "-eye")
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    property string iconName: ""
    property string text: ""
    /// The drawing, by the end of its file name, or ""
    property string piece: ""
    /// It was said again, also when it is the same
    signal said()
    /// What was said is to be gone at once
    signal unsaid()

    function say(iconName, text, piece = "") {
        root.iconName = iconName
        root.text = text
        root.piece = piece
        root.said()
    }
    function hush() { root.unsaid() }
}
