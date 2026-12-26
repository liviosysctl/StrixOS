// A fact of this machine on the first page of Settings: what, how much, and as fine strokes how full.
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
    Rectangle { visible: root.share < 0; width: parent.width; height: Theme.lineHair; color: Theme.rowLine }
    Ruler {
        visible: root.share >= 0
        width: parent.width
        height: Theme.space3
        still: 1
        high: Math.min(1, root.share)
        ink: root.share > 0.9 ? Theme.warning : Theme.light
    }
}
