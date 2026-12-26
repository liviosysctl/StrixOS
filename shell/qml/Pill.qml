// What was just done, in a word or two at the bottom of the screen (VolumeOsd): for what answers with
// nothing to be seen, a switch flicked with a key or something that went to the clipboard.
//   Pill.say("bell-off", "Do not disturb is on")
// The cup of staying awake is larger, and fills or empties while one looks (Cup):
//   Pill.say("coffee", "Staying awake", true)
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    property string iconName: ""
    property string text: ""
    /// What the symbol stands for was switched on
    property bool on: false
    /// It was said again, also when it is the same
    signal said()
    /// What was said is to be gone at once
    signal unsaid()

    function say(iconName, text, on = false) {
        root.iconName = iconName
        root.text = text
        root.on = on
        root.said()
    }
    function hush() { root.unsaid() }
}
