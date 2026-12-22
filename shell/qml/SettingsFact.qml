// A fact of this machine on the first page of Settings: what, how much, and as a hair line how full.
import QtQuick
import Strix

Column {
    id: root

    property string label
    property string value
    /// How much of it is used, 0 to 1; below 0 it is no share of anything
    property real share: -1

    spacing: Theme.space1

    Item {
        width: parent.width
        height: name.height
        Label { id: name; textStyle: "caption"; color: Theme.textMuted; text: root.label }
        Label {
            anchors.right: parent.right
            width: parent.width - name.width - Theme.space3
            horizontalAlignment: Text.AlignRight
            textStyle: "caption"
            text: root.value
            elide: Text.ElideRight
        }
    }
    Rectangle {
        width: parent.width
        height: Theme.lineHair
        color: Theme.border
        Rectangle {
            visible: root.share >= 0
            width: Math.round(parent.width * Math.min(1, root.share))
            height: Theme.lineBold
            y: -Theme.lineHair / 2
            radius: height / 2
            color: root.share > 0.9 ? Theme.warning : Theme.text
            opacity: 0.8
        }
    }
}
