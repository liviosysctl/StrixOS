// The frame of the investment slides around Aperture's slide (ApSheet): a dark slate bezel, thick
// at most of it and thin where the slide reaches into it, every step and every inner corner cut
// at forty-five degrees, and two notches down the right edge where the slide runs to the edge.
// It frames and does nothing else; who hangs from the ceiling hangs before it.
import QtQuick
import QtQuick.Shapes

Shape {
    id: frame

    preferredRendererType: Shape.CurveRenderer
    readonly property real thick: ApStyle.px(24)
    readonly property real thin: ApStyle.px(7)
    readonly property real mid: ApStyle.px(15)
    readonly property real cut: ApStyle.px(13)
    /// The band at the foot on the left, where the keys of the slide are stamped
    readonly property real band: ApStyle.px(28)
    /// The five teeth in the top edge at the right, as on the slides: square notches
    readonly property real tooth: ApStyle.px(10)
    readonly property var teeth: {
        const out = [], w = 13 / 1920, gap = 18 / 1920
        for (let i = 0; i < 5; i++) {
            const at = 0.893 + i * (w + gap)
            out.push([at, thick - tooth, true], [at + w, thick, true])
        }
        return out
    }
    /// The depth of the bezel along each edge, as [where it begins, its depth], from the
    /// upper left clockwise; where the depth changes, the step is cut at forty-five degrees,
    /// or square where a third value says so
    readonly property var alongTop: [[0, thick], [0.158, thin], [0.452, thick], [0.566, thin], [0.742, thick]].concat(teeth)
    readonly property var alongRight: [[0, thick], [0.33, 0], [0.365, mid], [0.645, 0], [0.68, thick]]
    readonly property var alongFoot: [[0, thick], [0.255, thin], [0.56, band]]
    readonly property var alongLeft: [[0, thin], [0.15, thick], [0.86, thin]]
    /// The inner outline of the bezel, clockwise
    readonly property var inner: {
        const W = width, H = height, c = cut
        const out = []
        const depth = (edge, f) => { let d = edge[0][1]; for (const s of edge) if (f >= s[0]) d = s[1]; return d }
        // An edge from its start to its end, the coordinate along it running from a to b;
        // put(along, depth) turns that into a point of the slide
        const walk = (edge, len, put) => {
            for (let i = 1; i < edge.length; i++) {
                const at = edge[i][0] * len, d0 = edge[i - 1][1], d1 = edge[i][1], step = edge[i][2] ? 0 : Math.abs(d1 - d0) / 2
                out.push(put(at - step, d0), put(at + step, d1))
            }
        }
        const top = alongTop, right = alongRight, foot = alongFoot, left = alongLeft
        const T0 = depth(top, 0), T1 = depth(top, 1), R0 = depth(right, 0), R1 = depth(right, 1)
        const F0 = depth(foot, 0), F1 = depth(foot, 1), L0 = depth(left, 0), L1 = depth(left, 1)
        // Along the top, left to right
        out.push(Qt.point(L1 + c, T0))
        walk(top, W, (a, d) => Qt.point(a, d))
        out.push(Qt.point(W - R0 - c, T1), Qt.point(W - R0, T1 + c))
        // Down the right
        walk(right, H, (a, d) => Qt.point(W - d, a))
        out.push(Qt.point(W - R1, H - F0 - c), Qt.point(W - R1 - c, H - F0))
        // Along the foot, right to left: its stops are given from the right
        walk(foot, W, (a, d) => Qt.point(W - a, H - d))
        out.push(Qt.point(L0 + c, H - F1), Qt.point(L0, H - F1 - c))
        // Up the left: its stops are given from the foot
        walk(left, H, (a, d) => Qt.point(d, H - a))
        out.push(Qt.point(L1, T0 + c), Qt.point(L1 + c, T0))
        return out
    }
    ShapePath {
        strokeColor: "transparent"
        fillColor: ApStyle.slate
        fillRule: ShapePath.OddEvenFill
        startX: 0; startY: 0
        PathLine { x: frame.width; y: 0 }
        PathLine { x: frame.width; y: frame.height }
        PathLine { x: 0; y: frame.height }
        PathLine { x: 0; y: 0 }
        PathPolyline { path: frame.inner }
    }
}
