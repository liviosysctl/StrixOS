// What comes out of the frame for a while: the dock at the bottom and the answer to the volume keys at
// the right (VolumeOsd). At rest nothing of it is there; `out` it is as deep as the bar, counted from the
// side of the screen, with a row of buttons in it. It grows and shrinks between the two by itself. It is
// put at that side and goes on where the frame ends (EdgeForm).
//   EdgePiece { side: Edges.Bottom; out: hover.hovered; span: row.width + 6
//       anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
//       Row { id: row; anchors.centerIn: parent; … } }
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    property int side: Edges.Bottom
    /// It is out, as long as what is in it needs (`span`)
    property bool out: false
    property real span: 0
    readonly property real reach: Theme.barHeight
    /// Off where there is no frame to come out of: over a window in full screen, and during a game (Play)
    property bool framed: Play.framed
    /// How deep the frame is
    readonly property alias frame: form.frame
    /// What stands in it; gone while it rests
    default property alias content: inner.data
    /// How far the buttons stand from its edge
    readonly property real inset: (Theme.barHeight - Theme.control) / 2
    /// How far its curves reach over its ends
    readonly property real over: form.over

    readonly property real foot: root.framed ? root.frame : 0
    /// How far it stands out of the frame
    property real rise: root.out ? root.reach - root.foot : 0
    readonly property real deep: root.foot + root.rise
    /// An even length, so what is in its middle is in the middle of the screen, on whole pixels. It comes
    /// out a little shorter than it will be
    property real along: 2 * Math.ceil(root.span / 2) - (root.out ? 0 : 2 * Theme.space6)
    Behavior on rise { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Behavior on along { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    width: form.upright ? root.deep : root.along
    height: form.upright ? root.along : root.deep

    EdgeForm {
        id: form
        side: root.side
        foot: root.foot
        x: root.side === Edges.Left ? root.foot : 0
        y: root.side === Edges.Top ? root.foot : 0
        width: upright ? root.rise : root.along
        height: upright ? root.along : root.rise
    }

    // It comes out of the side of the screen with the form, as what lies in a drawer does, and is never
    // seen outside it
    Item {
        id: inner
        x: root.side === Edges.Left ? root.deep - root.reach : 0
        y: root.side === Edges.Top ? root.deep - root.reach : 0
        width: form.upright ? root.reach : root.along
        height: form.upright ? root.along : root.reach
        clip: root.deep < root.reach
        opacity: root.out ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: root.out ? Theme.durBase : Theme.durFast } }
    }
}
