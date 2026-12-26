// One answer on a round scale (Gauge): what it is, small, at the upper edge as with every Reading, and how much of
// it, under that. It stands on the lower edge of the room it is given and is as wide as it.
//   Round { anchors.fill: parent; caption: "Memory"; value: 0.27; label: "8.4 of 31 GB" }
import QtQuick
import Strix

Item {
    id: root

    property string caption
    /// A word more, at the right of the caption
    property string detail
    /// 0 to 1, NaN where there is none
    property real value: NaN
    property string figure: isNaN(value) ? "–" : Math.round(100 * value) + "%"
    property string label

    implicitWidth: 158
    implicitHeight: 148

    Label { id: name; width: Math.min(implicitWidth, parent.width - (more.visible ? more.width + Theme.space2 : 0)); elide: Text.ElideRight; text: root.caption; textStyle: "caption"; color: Theme.textMuted }
    Label { id: more; visible: text !== ""; anchors.right: parent.right; text: root.detail; textStyle: "caption"; color: Theme.textMuted }
    // It steps to a new value, as all that is measured on the desktop (read/Pulse)
    Gauge {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
        width: Math.min(root.width, (root.height - name.height) / 0.8)
        height: implicitHeight
        value: root.value
        figure: root.figure
        label: root.label
        glides: false
    }
}
