// The word of the distro with the line and the motto under it, as Wordmark of StrixUI, but the word
// is the drawing of packages/logo: the point of its i is the moon, in the accent of the theme.
import QtQuick
import Strix

Column {
    id: root

    property string motto: "nocte vigilat"
    /// Not shown at all just now: no picture is held (Drawing)
    property alias needed: word.needed

    spacing: 2

    // The letters stand on the line of the wordmark's, in the 44 pixels of its style
    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 78
        height: 40
        Drawing { id: word; piece: "-word"; x: 1; y: -2; width: 77; height: 29 }
    }
    Rule { width: Math.max(78, motto.implicitWidth); anchors.horizontalCenter: parent.horizontalCenter }
    Label { id: motto; anchors.horizontalCenter: parent.horizontalCenter; text: root.motto; textStyle: "motto"; color: Theme.textMuted }
}
