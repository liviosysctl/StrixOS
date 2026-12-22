// What turns in the picture of this machine (ApMachine3D): the fan on its processor, the faster
// the more it has to do, and the two marks on the platter of its disk. Both lie level, and the
// picture is seen from one side only, so each is a flat drawing laid into the picture at its
// height: a turn of it costs next to nothing, where a turn in three dimensions had the whole
// machine drawn anew for every frame of the screen. What stands before the platter, the arm and
// the dotted line at the near corner, is drawn over the marks. The colours are those the light
// of the picture (ApProp3D) gives the sides of these parts.
import QtQuick
import QtQuick.Shapes

Item {
    id: turning

    /// The picture it lies on (ApProp3D)
    required property var picture
    property bool live: true
    /// How busy the processor is, 0 to 1
    property real load: 0
    readonly property real k: picture.view.k

    // A level place in the picture, in its units: what is in it lies flat at that height, its
    // middle at 0, 0
    component Flat: Item {
        id: flat
        property vector3d at
        readonly property var seen: (turning.width, turning.height, turning.k,
            [Qt.vector3d(0, 0, 0), Qt.vector3d(1, 0, 0), Qt.vector3d(0, 0, 1)].map(d => turning.picture.view.project(at.plus(d))))
        transform: Matrix4x4 {
            matrix: {
                const [o, x, z] = flat.seen
                return Qt.matrix4x4(x.x - o.x, z.x - o.x, 0, o.x, x.y - o.y, z.y - o.y, 0, o.y, 0, 0, 1, 0, 0, 0, 0, 1)
            }
        }
    }
    component Bar: Rectangle { antialiasing: true }

    // One turn after another, each as fast as the load is when it begins
    component Turn: NumberAnimation {
        id: turn
        property bool runs: turning.live && turning.visible
        property real takes: 2600
        property: "angle"
        onRunsChanged: again()
        Component.onCompleted: again()
        onFinished: again()
        function again() {
            stop()
            if (!runs) return
            from = target.angle % 360
            to = from + 360
            duration = takes
            start()
        }
    }

    // The marks on the platter
    Flat {
        id: platter
        property real angle: 0
        at: Qt.vector3d(-10, 10.4, 0)
        Turn { target: platter; takes: 2600 }
        Item {
            rotation: platter.angle
            Bar { x: 13; y: -1.5; width: 17; height: 3; color: "#9ea5af" }
            Bar { x: -26; y: 7.5; width: 12; height: 3; color: "#a6acb6" }
        }
    }

    // What stands before the platter
    function outline(points) { return "M" + points.map(p => { const q = picture.view.project(Qt.vector3d(p[0], p[1], p[2])); return q.x + "," + q.y }).join("L") + "Z" }
    component Face: ShapePath { property string d; strokeColor: "transparent"; strokeWidth: -1; PathSvg { path: d } }
    Shape {
        id: before
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        readonly property var seen: [turning.width, turning.height, turning.k]
        /// The arm: a corner of it, along and across it from its middle, at a height
        function arm(s, t, y) {
            const a = turning.picture.arm, r = a.turn * Math.PI / 180, x = a.at[0] + a.size[0] / 2 * s - a.pivot[0], z = a.at[2] + a.size[2] / 2 * t - a.pivot[1]
            return [a.pivot[0] + x * Math.cos(r) + z * Math.sin(r), a.at[1] + a.size[1] / 2 * y, a.pivot[1] - x * Math.sin(r) + z * Math.cos(r)]
        }
        /// The dots of the line at the near corner, a side of each
        function dots(side) {
            let d = ""
            for (let i = 0; i < 8; i++) d += turning.outline(side.map(p => [55 + p[0] * 1.5, 94 - i * 11 + p[1] * 1.5, 45 + p[2] * 1.5]))
            return d
        }
        Face { fillColor: "#666c74"; d: (before.seen, turning.outline([before.arm(-1, -1, 1), before.arm(1, -1, 1), before.arm(1, 1, 1), before.arm(-1, 1, 1)])) }
        Face { fillColor: "#4a4f56"; d: (before.seen, turning.outline([before.arm(-1, 1, 1), before.arm(1, 1, 1), before.arm(1, 1, -1), before.arm(-1, 1, -1)])) }
        Face { fillColor: "#75ffff"; d: (before.seen, before.dots([[-1, 1, -1], [1, 1, -1], [1, 1, 1], [-1, 1, 1]])) }
        Face { fillColor: "#6ff1ec"; d: (before.seen, before.dots([[-1, 1, 1], [1, 1, 1], [1, -1, 1], [-1, -1, 1]])) }
        Face { fillColor: "#68d0cd"; d: (before.seen, before.dots([[1, 1, 1], [1, 1, -1], [1, -1, -1], [1, -1, 1]])) }
    }

    // The fan: its blades one over the other from their lower side to their upper one, so that
    // they look as thick as they are, and the hub on them
    Item {
        id: fan
        property real angle: 0
        readonly property int layers: Math.max(2, Math.ceil(1.2 * turning.k))
        Turn { target: fan; takes: 2600 - 2000 * Math.min(1, turning.load) }
        Repeater {
            model: fan.layers
            Flat {
                id: slice
                required property int index
                readonly property bool upper: index === fan.layers - 1
                at: Qt.vector3d(-10, 247.4 + 1.3 * index / (fan.layers - 1), 0)
                Item {
                    rotation: -fan.angle
                    Repeater {
                        model: 3
                        Bar { required property int index; x: -20; y: -4.5; width: 40; height: 9; rotation: index * 60; color: slice.upper ? "#fcfeff" : "#b4b8bf" }
                    }
                }
            }
        }
        Flat { at: Qt.vector3d(-10, 249.2, 0); Bar { x: -6; y: -6; width: 12; height: 12; radius: 6; color: "#6bdeda" } }
        Flat { at: Qt.vector3d(-10, 250, 0); Bar { x: -6; y: -6; width: 12; height: 12; radius: 6; color: "#75ffff" } }
    }
}
