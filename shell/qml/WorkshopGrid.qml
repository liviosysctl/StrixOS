// The ground of a run: a wide grid of small faint dots, as on the canvas of n8n. What runs lights the dots around it.
//   WorkshopGrid { lights: [{ x, y, width, height, power }]; shift: Qt.point(0, 0) }     // power below 0 is a fault
//   grid.ring(x, y)     // a step is done: a ring of light goes out from there
import QtQuick
import Strix

ShaderEffect {
    id: root

    property var lights: []
    property point shift: Qt.point(0, 0)
    function ring(x, y) {
        if (Theme.reducedMotion || !visible) return
        going.stop()
        middle = Qt.point(x, y)
        going.start()
    }

    /// How much of it at the top and at the foot holds words and stays free
    property point edge: Qt.point(0, 0)
    property real pitch: 36
    property size size: Qt.size(width, height)
    function box(i) { const l = lights[i]; return l ? Qt.vector4d(l.x + l.width / 2, l.y + l.height / 2, l.width / 2, l.height / 2) : Qt.vector4d(-9999, -9999, 0, 0) }
    property vector4d a: box(0)
    property vector4d b: box(1)
    property vector4d c: box(2)
    property vector4d d: box(3)
    property vector4d power: Qt.vector4d(lights[0]?.power ?? 0, lights[1]?.power ?? 0, lights[2]?.power ?? 0, lights[3]?.power ?? 0)
    Behavior on power { PropertyAnimation { duration: Theme.durReveal } }
    property point middle: Qt.point(0, 0)
    property real front: 0
    property real strength: 0
    property vector4d wave: Qt.vector4d(middle.x, middle.y, front, strength)
    property color ink: Theme.text
    property color light: Theme.accentText
    property color fault: Theme.error
    fragmentShader: Qt.resolvedUrl("workshopgrid.frag.qsb")

    ParallelAnimation {
        id: going
        NumberAnimation { target: root; property: "front"; from: 0; to: 460; duration: Theme.durLoop; easing.type: Easing.OutSine }
        NumberAnimation { target: root; property: "strength"; from: 0.7; to: 0; duration: Theme.durLoop; easing.type: Easing.InQuad }
    }
}
