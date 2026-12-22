// The engraved strokes of the design system (Hatch) for what is measured again and again. They step to
// a new value where those glide for more than half a second: with memory and heat moving on every
// beat, the whole desktop would be drawn anew without a pause.
//   Strokes { width: parent.width; height: 24; value: Load.memory }
import QtQuick
import Strix

Item {
    id: root

    property real value: 0
    property color color: Theme.text
    /// As many as stand at the pitch of the hatching, give or take one: the last ends with the words
    readonly property int count: Math.max(2, Math.round((width - 2) / Theme.hatch) + 1)

    implicitWidth: 136
    implicitHeight: 24

    Repeater {
        model: root.count
        Rectangle {
            required property int index
            /// How much of this stroke the value covers: the one on the edge stands in between
            readonly property real lit: Math.max(0, Math.min(1, root.value * root.count - index))
            x: Math.round(index * (root.width - 2) / (root.count - 1))
            width: 2
            height: root.height
            radius: 1
            color: Theme.alpha(root.color, 0.14 + 0.86 * lit)
        }
    }
}
