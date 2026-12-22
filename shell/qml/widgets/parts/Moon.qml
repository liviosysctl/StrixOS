// The moon as it stands tonight, engraved: the lit part in the ink, the dark part as hatching. In
// the north the light grows from the right; seen from the south it is turned over.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    /// 0 new, 0.5 full, up to 1
    property real phase: 0.4
    property bool south: false

    readonly property real r: Math.min(width, height) / 2 - 1
    readonly property real c: Math.min(width, height) / 2
    /// How far the edge of the light bulges, as a share of the radius: 1 at new, 0 at the quarters
    readonly property real edge: Math.cos(phase * 2 * Math.PI)

    implicitWidth: 72
    implicitHeight: 72
    rotation: south ? 180 : 0

    // Hatching over the dark part: strokes between the rim and the edge of the light
    readonly property string dark: {
        let path = ""
        const waxing = root.phase < 0.5
        for (let y = -r + 3; y < r - 1; y += 4) {
            const half = Math.sqrt(r * r - y * y)
            const inner = half * edge
            const from = waxing ? -half : -inner, to = waxing ? inner : half
            if (to - from > 1.5) path += "M" + (c + from + 0.5).toFixed(1) + " " + (c + y).toFixed(1) + "L" + (c + to - 0.5).toFixed(1) + " " + (c + y).toFixed(1)
        }
        return path
    }
    readonly property string light: {
        const waxing = root.phase < 0.5, rx = Math.max(0.01, Math.abs(edge) * r)
        // The outer rim on the lit side, then back along the edge of the light
        return "M" + c + " " + (c - r) + "A" + r + " " + r + " 0 0 " + (waxing ? 1 : 0) + " " + c + " " + (c + r)
            + "A" + rx + " " + r + " 0 0 " + ((edge > 0) === waxing ? 0 : 1) + " " + c + " " + (c - r) + "Z"
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: Theme.alpha(Theme.text, 0.32); strokeWidth: 1; fillColor: "transparent"; PathSvg { path: root.dark || "M0 0" } }
        ShapePath { strokeColor: "transparent"; fillColor: Theme.text; PathSvg { path: root.light } }
        ShapePath { strokeColor: Theme.alpha(Theme.text, 0.6); strokeWidth: 1; fillColor: "transparent"; PathAngleArc { centerX: root.c; centerY: root.c; radiusX: root.r; radiusY: root.r; startAngle: 0; sweepAngle: 360 } }
    }
}
