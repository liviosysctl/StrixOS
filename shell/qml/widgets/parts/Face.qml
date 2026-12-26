// The dial of a clock, engraved: sixty strokes, the hours longer, the four quarters longest, and
// hands that are strokes of the same hand. The second hand is the only thing in the light.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    property var now: new Date()
    property bool seconds: false
    /// Roman figures inside the strokes, where the dial is large enough
    property bool figures: width >= 240

    readonly property real r: Math.min(width, height) / 2
    readonly property real mid: r

    function ring(every, except, length) {
        let path = ""
        for (let i = 0; i < 60; i += 1) {
            if (i % every !== 0 || (except && i % except === 0)) continue
            const a = i * Math.PI / 30, s = Math.sin(a), c = -Math.cos(a), o = r - 1, n = r - 1 - length
            path += "M" + (mid + s * n).toFixed(2) + " " + (mid + c * n).toFixed(2) + "L" + (mid + s * o).toFixed(2) + " " + (mid + c * o).toFixed(2)
        }
        return path
    }

    implicitWidth: 136
    implicitHeight: 136

    Shape {
        width: 2 * root.r
        height: 2 * root.r
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: Theme.alpha(Theme.text, 0.34); strokeWidth: 1; fillColor: "transparent"; capStyle: ShapePath.FlatCap; PathSvg { path: root.ring(1, 5, Math.max(4, root.r * 0.06)) } }
        ShapePath { strokeColor: Theme.alpha(Theme.text, 0.8); strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.FlatCap; PathSvg { path: root.ring(5, 15, Math.max(7, root.r * 0.1)) } }
        ShapePath { strokeColor: Theme.text; strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.FlatCap; PathSvg { path: root.ring(15, 0, Math.max(10, root.r * 0.14)) } }
    }
    Repeater {
        model: root.figures ? ["XII", "III", "VI", "IX"] : []
        Label {
            required property string modelData
            required property int index
            readonly property real a: index * Math.PI / 2
            x: root.mid + Math.sin(a) * root.r * 0.7 - width / 2
            y: root.mid - Math.cos(a) * root.r * 0.7 - height / 2
            text: modelData
            textStyle: "subtitle"
            color: Theme.textMuted
        }
    }
    component Hand: Rectangle {
        property real length
        property real tail: root.r * 0.12
        property real turn
        x: root.mid - width / 2
        y: root.mid - length
        height: length + tail
        radius: width / 2
        antialiasing: true
        transform: Rotation { origin.x: width / 2; origin.y: length; angle: turn }
    }
    Hand { width: Math.max(3, root.r * 0.045); length: root.r * 0.5; turn: (root.now.getHours() % 12 + root.now.getMinutes() / 60) * 30; color: Theme.text }
    Hand { width: Math.max(2, root.r * 0.028); length: root.r * 0.78; turn: root.now.getMinutes() * 6; color: Theme.text }
    Hand { visible: root.seconds; width: 1.5; length: root.r * 0.84; tail: root.r * 0.2; turn: root.now.getSeconds() * 6; color: Theme.accentText }
    // The pin all of them turn on, with a ring of the plate around it
    Rectangle { x: root.mid - 5; y: root.mid - 5; width: 10; height: 10; radius: 5; color: root.seconds ? Theme.accentText : Theme.text; border.width: 2; border.color: Theme.surface }
}
