// The line from one field of a run to the next. It is lit once the first one is done, and as long as the second one
// runs a point of light goes along it.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    /// Its beginning, its two handles and its end: x and y of each
    property var p: [0, 0, 0, 0, 0, 0, 0, 0]
    property bool lit: false
    property bool flows: false

    property real reach: lit ? 1 : 0
    Behavior on reach { NumberAnimation { duration: Theme.durResolve; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    /// Where it comes from as it arrives, for its tip
    readonly property real lean: Math.atan2(p[7] - p[5], p[6] - p[4])

    component Line: ShapePath {
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        startX: root.p[0]
        startY: root.p[1]
        PathCubic { control1X: root.p[2]; control1Y: root.p[3]; control2X: root.p[4]; control2Y: root.p[5]; x: root.p[6]; y: root.p[7] }
    }
    Shape {
        preferredRendererType: Shape.CurveRenderer
        Line { strokeColor: Theme.alpha(Theme.text, 0.2); strokeWidth: 1.5 }
        Line { strokeColor: root.reach > 0 ? Theme.light : "transparent"; strokeWidth: 2; trim.end: Math.max(0.0001, root.reach) }
        ShapePath {
            fillColor: "transparent"
            strokeColor: root.reach === 1 ? Theme.light : Theme.alpha(Theme.text, 0.3)
            strokeWidth: root.reach === 1 ? 2 : 1.5
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            startX: root.p[6] - 8 * Math.cos(root.lean - 0.7)
            startY: root.p[7] - 8 * Math.sin(root.lean - 0.7)
            PathLine { x: root.p[6]; y: root.p[7] }
            PathLine { x: root.p[6] - 8 * Math.cos(root.lean + 0.7); y: root.p[7] - 8 * Math.sin(root.lean + 0.7) }
        }
    }

    Loop { id: loop; running: root.flows && root.reach === 1; duration: 1900; easing.type: Easing.InOutSine }
    function on(axis, w) { const v = 1 - w; return v * v * v * p[axis] + 3 * v * v * w * p[2 + axis] + 3 * v * w * w * p[4 + axis] + w * w * w * p[6 + axis] }
    Repeater {
        model: 5
        Rectangle {
            required property int index
            readonly property real w: Math.max(0, loop.way - index * 0.018)
            visible: loop.moves && loop.way > 0
            width: 7 - index
            height: width
            radius: width / 2
            color: index === 0 ? Theme.light : Theme.accentText
            opacity: (1 - index * 0.19) * Math.min(1, 8 * Math.min(loop.way, 1 - loop.way))
            x: root.on(0, w) - width / 2
            y: root.on(1, w) - height / 2
        }
    }
}
