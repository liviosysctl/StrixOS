// What was just done, in a word or two where the volume shows (VolumeOsd): for what answers with
// nothing to be seen, a switch flicked with a key or something that went to the clipboard.
//   Pill.say("bell-off", "Do not disturb is on")
pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    property string iconName: ""
    property string text: ""
    /// It was said again, also when it is the same
    signal said()

    function say(iconName, text) {
        root.iconName = iconName
        root.text = text
        root.said()
    }
}
