// How full something is, as engraved strokes (Hatch of the design system), with a line of words
// under it. From `high` on it is too full, and a sign beside the words says so.
import QtQuick
import Strix

Item {
    id: root

    property real value: 0
    property real high: 0.92
    /// The words under it, at the left and, where there is room, at the right
    property string note
    property string aside
    property bool warned: value >= high
    property real strokes: 24

    implicitWidth: 136
    implicitHeight: strokes + (note !== "" || aside !== "" ? Theme.space2 + 16 : 0)

    // It glides to a new value, and every step of that draws the whole desktop again: a change too
    // small to be seen on a stroke is left out
    Hatch {
        id: hatch
        width: parent.width + 2
        height: root.strokes
        value: Math.round(root.value * count * 2) / (count * 2)
    }
    Icon {
        id: sign
        visible: root.warned
        anchors.bottom: parent.bottom
        size: 14
        name: "triangle-alert"
        color: Theme.warning
    }
    Label {
        id: begin
        anchors.bottom: parent.bottom
        x: sign.visible ? sign.width + Theme.space1 : 0
        width: Math.min(implicitWidth, parent.width - x)
        elide: Text.ElideRight
        text: root.note
        textStyle: "caption"
        color: root.warned ? Theme.text : Theme.textMuted
    }
    Label {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        visible: implicitWidth + begin.x + begin.width + Theme.space2 <= parent.width
        text: root.aside
        textStyle: "caption"
        color: Theme.textMuted
    }
}
