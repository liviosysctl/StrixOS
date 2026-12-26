// The way of the sun over a day: its height as a curve over the line of the horizon, what is behind
// it drawn full, what is ahead faint, and the sun itself where it stands now.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    /// Shares of the day from 0 to 1, midnight to midnight
    property real rise: 0.33
    property real set: 0.69
    property real now: 0.5

    readonly property real noon: (rise + set) / 2
    readonly property real half: Math.max(0.02, (set - rise) / 2)
    /// The horizon: the day over it is as wide as the day is long, so in winter it stands high
    readonly property real ground: Math.round(py(rise))
    function px(t) { return t * width }
    function py(t) { return 8 + (1 - Math.cos((t - noon) * 2 * Math.PI)) / 2 * (height - 12) }
    function curve(from, to) {
        const out = []
        const n = 48
        for (let i = 0; i <= n; i++) { const t = from + (to - from) * i / n; out.push(Qt.point(px(t), py(t))) }
        return out
    }

    implicitWidth: 136
    implicitHeight: 64

    Rectangle { y: root.ground; width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.22) }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: Theme.alpha(Theme.text, 0.3); strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathPolyline { path: root.curve(0, 1) } }
        ShapePath { strokeColor: Theme.text; strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathPolyline { path: root.curve(0, Math.max(0.001, root.now)) } }
    }
    readonly property bool day: now > rise && now < set
    Rectangle {
        x: root.px(root.now) - width / 2
        y: root.py(root.now) - height / 2
        width: 14
        height: 14
        radius: width / 2
        color: root.day ? Theme.accent : Theme.surface
        border.width: 2
        border.color: root.day ? Theme.surface : Theme.text
    }
}
