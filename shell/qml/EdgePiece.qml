// One of the four pieces of the shell, in the middle of each side of the screen: the bar at the top,
// the dock at the bottom, the way to the windows at the left and to the messages at the right (Sides).
// The answer to the volume keys is one too (VolumeOsd). All of them are the same form (EdgeForm) with
// the same two measures: at rest a thin tab that stays in the gap beside the windows, and `out` as deep
// as the bar, with a row of buttons in it. It grows and shrinks between them by itself.
//   EdgePiece { side: Edges.Bottom; out: hover.hovered; span: row.width + 6
//       anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
//       Row { id: row; anchors.centerIn: parent; … } }
import QtQuick
import Quickshell
import Strix

EdgeForm {
    id: root

    /// It is out: as long as what is in it needs (`span`) and as deep as the bar
    property bool out: true
    property real span: restSpan
    property real reach: Theme.barHeight
    /// At rest
    property real restSpan: 4 * Theme.space6
    property real rest: Theme.dockRest
    /// What stands in it; gone while it rests
    default property alias content: inner.data
    /// How far the buttons stand from its edge
    readonly property real inset: (Theme.barHeight - Theme.control) / 2

    /// How long it is once it has grown. An even length, so what is in its middle is in the middle of
    /// the screen, on whole pixels
    readonly property real goal: 2 * Math.ceil((root.out ? root.span : root.restSpan) / 2)
    property real along: root.goal
    property real deep: root.out ? root.reach : root.rest
    Behavior on along { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Behavior on deep { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    width: root.upright ? root.deep : root.along
    height: root.upright ? root.along : root.deep

    // It comes out of the edge of the screen with the piece, as what lies in a drawer does, and is never
    // seen outside it
    Item {
        id: inner
        x: root.side === Edges.Left ? root.deep - root.reach : 0
        y: root.side === Edges.Top ? root.deep - root.reach : 0
        width: root.upright ? root.reach : root.along
        height: root.upright ? root.along : root.reach
        clip: root.deep < root.reach
        opacity: root.out ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: root.out ? Theme.durBase : Theme.durFast } }
    }
}
