// The word of the distro, in the letters of the titles: the point of its i is the moon, in the accent of
// the picture. With `motto`, the line and the motto stand under it.
//   Word { }                              // as a signature, with the motto
//   Word { size: 96; motto: "" }          // alone, this high
// The logo package draws the same word for what cannot run QML (packages/theme-engine/src/mark/word.svg).
import QtQuick
import Strix

Column {
    id: root

    property string motto: "nocte vigilat"
    /// The size of its letters
    property real size: Theme.styles.emblem.pixelSize

    spacing: Theme.space1
    Accessible.role: Accessible.StaticText
    Accessible.name: "Strix"

    // Only the letters and the moon count, not the room a line of text has above and below
    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 1.646 * root.size
        height: 0.86 * root.size
        Text {
            id: letters
            y: 0.846 * root.size - baselineOffset
            text: "Strıx"
            color: Theme.text
            font.family: Theme.serif
            font.pixelSize: root.size
            font.weight: Font.DemiBold
            font.letterSpacing: 0.012 * root.size
            textFormat: Text.PlainText
            Accessible.ignored: true
        }
        // Over the stem of the i, on the height of the S
        Rectangle {
            width: 0.156 * root.size
            height: width
            radius: width / 2
            x: 1.157 * root.size - radius
            y: 0.0025 * root.size
            color: Theme.accent
        }
    }
    Rule { visible: root.motto !== ""; width: Math.max(1.646 * root.size, motto.implicitWidth); anchors.horizontalCenter: parent.horizontalCenter }
    Label { id: motto; visible: root.motto !== ""; anchors.horizontalCenter: parent.horizontalCenter; text: root.motto; textStyle: "motto"; color: Theme.textMuted }
}
