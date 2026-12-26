// The kitchen timer of the design system (Dial) for the desktop: its strokes stand in the ink and in the
// light of the hour while the time runs, so a timer at rest does not call. Sixty strokes round the rim,
// one for each minute of an hour; while it stands a press or a drag on the rim sets the minutes
// (`turned`), a press in the middle is `pressed`. With the keyboard the arrows set the minutes, Space
// and Return press. What stands in the middle is its content.
//   Minutes { seconds: left; running: on; onTurned: s => left = s; onPressed: on = !on }
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    property int seconds: 0
    property bool running: false
    /// What one turn of the face holds, in seconds
    property int turn: 3600
    readonly property color lit: running ? Theme.accentText : Theme.text
    signal turned(int seconds)
    signal pressed()
    default property alias content: middle.data

    readonly property real share: Math.max(0, Math.min(1, seconds / turn))
    readonly property real size: Math.min(width, height)
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real outer: size / 2 - 2
    readonly property real longStroke: Math.max(8, size * 0.075)
    readonly property real shortStroke: Math.max(4, size * 0.035)
    /// Strokes that are lit whole; the next one is lit by what is left over
    readonly property int whole: Math.floor(share * 60 + 1e-6)
    readonly property real rest: share * 60 - whole

    function stroke(i) {
        const a = (i * 6 - 90) * Math.PI / 180, l = i % 5 === 0 ? longStroke : shortStroke
        return [Qt.point(cx + Math.cos(a) * outer, cy + Math.sin(a) * outer),
                Qt.point(cx + Math.cos(a) * (outer - l), cy + Math.sin(a) * (outer - l))]
    }
    function strokes(from, to) { const out = []; for (let i = from; i < to; i++) out.push(stroke(i)); return out }
    /// The whole minutes at a point on the face, from twelve o'clock round; 60 at the top after a turn
    function minutesAt(x, y) {
        let a = Math.atan2(x - cx, cy - y)
        if (a < 0) a += 2 * Math.PI
        const m = Math.round(a / (2 * Math.PI) * 60)
        return m === 0 && share > 0.5 ? 60 : m
    }
    function onRim(x, y) { return Math.hypot(x - cx, y - cy) > outer * 0.55 }

    implicitWidth: 160
    implicitHeight: 160

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.alpha(Theme.text, 0.22)
            strokeWidth: 1.5
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            PathMultiline { paths: root.strokes(Math.min(60, root.whole + 1), 60) }
        }
        ShapePath {
            strokeColor: Theme.alpha(root.lit, 0.22 + 0.78 * root.rest)
            strokeWidth: 1.5
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            PathMultiline { paths: root.whole < 60 ? [root.stroke(root.whole)] : [] }
        }
        ShapePath {
            strokeColor: root.lit
            strokeWidth: 2
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            PathMultiline { paths: root.strokes(0, root.whole) }
        }
        // The hand, where the time that is left ends
        ShapePath {
            id: hand
            strokeColor: root.seconds > 0 ? root.lit : "transparent"
            strokeWidth: 1.5
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            readonly property real a: (root.share * 360 - 90) * Math.PI / 180
            startX: root.cx + Math.cos(a) * root.outer * 0.6
            startY: root.cy + Math.sin(a) * root.outer * 0.6
            PathLine { x: root.cx + Math.cos(hand.a) * (root.outer + 1); y: root.cy + Math.sin(hand.a) * (root.outer + 1) }
        }
    }

    Item {
        id: middle
        anchors.centerIn: parent
        width: root.outer * 1.1
        height: root.outer * 1.1
    }

    // The rim takes presses and drags only on its ring, so a drag that starts in the middle is left to
    // what holds the dial (on the desktop it moves the widget)
    Item {
        anchors.fill: parent
        containmentMask: QtObject {
            function contains(point: point): bool { return root.onRim(point.x, point.y) && Math.hypot(point.x - root.cx, point.y - root.cy) < root.outer + 6 }
        }
        HoverHandler { cursorShape: root.running ? Qt.ArrowCursor : Qt.PointingHandCursor }
        // look: pointer because the arrow keys of the middle set the minutes too
        TapHandler { enabled: !root.running; onTapped: (point) => root.turned(root.minutesAt(point.position.x, point.position.y) * root.turn / 60) }
        DragHandler {
            target: null
            enabled: !root.running
            onCentroidChanged: if (active) root.turned(root.minutesAt(centroid.position.x, centroid.position.y) * root.turn / 60)
        }
    }
    Item {
        anchors.fill: parent
        containmentMask: QtObject {
            function contains(point: point): bool { return !root.onRim(point.x, point.y) }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: root.pressed() }

        id: press
        readonly property bool visualFocus: activeFocus
        /// The minutes that stand, one more or one less
        function step(by) { if (!root.running) root.turned(Math.max(0, Math.min(60, Math.round(root.seconds / 60) + by)) * root.turn / 60) }
        activeFocusOnTab: true
        Keys.onSpacePressed: root.pressed()
        Keys.onReturnPressed: root.pressed()
        Keys.onUpPressed: press.step(1)
        Keys.onDownPressed: press.step(-1)
        Accessible.role: Accessible.Button
        Accessible.name: root.running ? "Pause the timer" : "Start the timer"
        Accessible.onPressAction: root.pressed()
        FocusRing { target: press; anchors.margins: 0; targetRadius: root.outer }
    }
}
