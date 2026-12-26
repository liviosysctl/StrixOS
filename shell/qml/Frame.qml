// One side of the frame around the picture: a thin dark stretch in the middle of a side of the screen,
// which runs out into the edge at both ends in a long soft curve, so the corners belong to the picture.
// It is there to be seen and for nothing else: it takes no pointer and has no name. The bar is the same
// frame where it is deeper (Bar), the dock and the answer to the volume keys come out of it (EdgePiece).
// All four lie on the picture (Background), under the windows, which keep clear of them.
//   Frame { side: Edges.Left }
import QtQuick
import Quickshell
import Strix

EdgeForm {
    id: root

    /// How much of the side it takes
    property real share: 0.64
    /// It is at least as long as this
    property real least: 0

    readonly property real whole: parent ? (root.upright ? parent.height : parent.width) : 0
    readonly property real along: 2 * Math.round(Math.max(root.least, root.share * root.whole) / 2)

    runs: Math.min(240, 0.16 * root.whole)
    lies: 0
    dust: 0
    // Nothing that is only to be seen stands around a game
    opacity: Play.framed ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    width: root.upright ? root.frame : root.along
    height: root.upright ? root.along : root.frame
    x: root.side === Edges.Left || !parent ? 0 : (parent.width - width) / (root.upright ? 1 : 2)
    y: root.side === Edges.Top || !parent ? 0 : (parent.height - height) / (root.upright ? 2 : 1)
}
