// The brow of the owl in the lens: with it the lens looks back. It lies in a Lens, in the colour of
// its hair line but fainter, since it is an area and no line. It comes slowly while `looks` holds;
// when that ends it is gone at once. The picture is loaded for that time only. With reduced motion
// there is none.
//   Lens { Brow { looks: ... } }
import QtQuick
import Strix

Drawing {
    id: root

    property bool looks: false
    /// How long it takes to come
    property int arrival: 2000
    readonly property bool due: root.looks && !Theme.reducedMotion && status === Image.Ready

    anchors.fill: parent
    piece: "-brow"
    needed: root.looks && !Theme.reducedMotion || root.opacity > 0
    opacity: 0
    visible: opacity > 0

    onDueChanged: {
        fade.to = root.due ? 0.3 : 0
        fade.duration = root.due ? root.arrival : Theme.durInstant
        fade.restart()
    }
    NumberAnimation { id: fade; target: root; property: "opacity"; easing.type: Easing.InOutQuad }
}
