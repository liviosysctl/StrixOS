// GLaDOS's own pointer on Aperture's sheet (on the desktop she has one of Strix, StaffCursors).
// The pointer of the desktop is yours, and here she never moves it: what she points at and
// presses, she does with this one. It carries no name: it is a small dark dart, the housing of her head, with her eye
// in it, the amber lamp of her eye in a dark ring. Its light rim and a soft shadow keep it seen
// on the pale slide and on a dark desktop alike; a dotted hairline in the slate of the ink goes
// back to where she hangs for as long as it travels. It comes out of her when the stage wants it
// somewhere (`to`, in the sheet's coordinates), travels in a bow, rests there, and goes home
// and fades when it is no longer wanted (`wanted`). `press()` is a click: the dart gives, the
// lamp brightens, and a fine ring spreads from its tip.
//   ApCursor { home: Qt.point(300, 320); to: Qt.point(900, 500); wanted: true }
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: hand

    /// Where it comes from and goes back to: GLaDOS
    property point home: Qt.point(0, 0)
    /// Where its tip should be
    property point to: home
    property bool wanted: false
    readonly property color tint: ApStyle.eye("glados")
    /// Where its tip is
    property real tipX: home.x
    property real tipY: home.y
    readonly property point goal: wanted ? to : home
    onGoalChanged: { travelX.to = goal.x; travelY.to = goal.y; travel.restart() }
    readonly property bool moving: travel.running
    /// The time it takes: longer for a long way, never slow
    readonly property real span: Math.max(380, Math.min(900, 260 + 0.5 * Math.hypot(goal.x - tipX, goal.y - tipY)))
    // Across at one pace and down at another: the way bends, as a hand moves
    ParallelAnimation {
        id: travel
        NumberAnimation { id: travelX; target: hand; property: "tipX"; duration: ApStyle.ms(hand.span); easing.type: Easing.OutCubic }
        NumberAnimation { id: travelY; target: hand; property: "tipY"; duration: ApStyle.ms(hand.span); easing.type: Easing.InOutQuad }
    }
    function press() { click.restart() }
    /// A measure of the sheet, not rounded: the arrowhead keeps its shape at any size
    function m(n) { return n * ApStyle.u }

    anchors.fill: parent
    opacity: wanted || moving ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: ApStyle.ms(260) } }

    // The line back to her: a hairline, and only while it travels
    Shape {
        anchors.fill: parent
        opacity: hand.moving ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(420) } }
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: ApStyle.rule
            strokeWidth: Math.max(1, hand.m(1.2))
            strokeStyle: ShapePath.DashLine
            dashPattern: [2, 5]
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            startX: hand.home.x; startY: hand.home.y
            // Never a straight line: Qt 6.12 dashes a quad folded onto a vertical line for ever
            PathQuad { x: hand.tipX; y: hand.tipY; controlX: (hand.home.x + hand.tipX) / 2 + ApStyle.px(16); controlY: Math.min(hand.home.y, hand.tipY) - ApStyle.px(40) }
        }
    }

    // A press, on the sheet under its tip: one ring that spreads from it
    Rectangle {
        id: ring
        property real grow: 0
        x: hand.tipX - width / 2
        y: hand.tipY - height / 2
        width: hand.m(8 + 24 * grow)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: Math.max(1, hand.m(1.5))
        border.color: ApStyle.rule
        opacity: grow > 0 ? 0.7 * (1 - grow) : 0
    }
    SequentialAnimation {
        id: click
        ParallelAnimation {
            SequentialAnimation {
                PropertyAction { target: body; property: "lit"; value: true }
                NumberAnimation { target: body; property: "dip"; to: 0.88; duration: ApStyle.ms(70); easing.type: Easing.OutQuad }
                NumberAnimation { target: body; property: "dip"; to: 1; duration: ApStyle.ms(160); easing.type: Easing.OutBack; easing.overshoot: 1.4 }
                PropertyAction { target: body; property: "lit"; value: false }
            }
            SequentialAnimation {
                NumberAnimation { target: ring; property: "grow"; from: 0.01; to: 1; duration: ApStyle.ms(300); easing.type: Easing.OutCubic }
                PropertyAction { target: ring; property: "grow"; value: 0 }
            }
        }
    }

    Item {
        id: body
        property real dip: 1
        /// While pressed her lamp burns brighter
        property bool lit: false
        x: hand.tipX
        y: hand.tipY

        ApDart { unit: ApStyle.u; dip: body.dip; lit: body.lit; tint: hand.tint }
    }
}
