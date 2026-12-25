// An employee of the investment slides of Aperture, in three dimensions: the flat black
// pictogram with its thin white rim that the films of Portal 2 move about their buildings
// (`model`, made by ApertureAssets/import.sh human), a cut-out standing upright in the scene
// and lit by its light, so that it throws its shadow on the floor. It moves the way they do:
//   - it is a plate, and it turns about its upright to look at something; on the way it is
//     seen on edge for a moment
//   - head, body, arms and legs are stiff pieces that turn at the neck, the shoulders and the
//     hips, in the plane of the plate
//   - it holds a pose dead still for seconds and goes to the next one in a short eased move
//   - it walks in its plane, towards its own +x: the legs swing apart and together, the arms
//     against them, the body leans a little and is lowest where the legs are furthest apart,
//     a step in 0.45 s, and its feet do not slide
// What it does is given as steps (`run`): a pose to go to, a time to hold, a place to walk to,
// a turn. Where the model is missing it is the drawn pictogram (ApMan) on a card.
//   ApPerson3D { model: "file:///…/Human.qml"; tall: 115; position: Qt.vector3d(0, 0, 0) }
import QtQuick
import QtQuick3D
import Quickshell.Io

Node {
    id: man

    /// The QML file of the figure, or nothing for the drawn stand-in
    property string model: ""
    /// Its height in units of the scene
    property real tall: 100
    /// It moves only while this is true
    property bool live: true
    /// Which way its plate faces, in degrees about the upright: 0 faces +z and walks to +x
    property real heading: 0
    /// It looks straight out of the picture, at whoever sits before it, and nothing turns it
    property bool front: false
    /// The heading at which it faces the camera, and the rotation that turns the stand-in's
    /// card to the camera
    property real toCamera: 0
    property vector3d facing: Qt.vector3d(0, 0, 0)
    /// The pose: degrees at the joints (arms and legs forward, towards its +x, the body leaning
    /// forward, the head tipped forward), how far it is lifted (in heights) and how far it has
    /// fallen over backwards about its heels (degrees; 90 lies flat)
    property real legLeft: 0
    property real legRight: 0
    property real armLeft: 0
    property real armRight: 0
    property real head: 0
    property real lean: 0
    property real lift: 0
    property real fall: 0
    /// It is on its way somewhere, or in the middle of a move
    readonly property bool busy: queue.length > 0 || step !== null
    /// What it holds in its right hand (a Node of the scene, the portal gun): carried by the arm,
    /// in the arm's units, which are the figure's own (`high` of them from its feet to its head)
    property Node held: null
    onHeldChanged: hold()
    function hold() { if (held && figure.item && figure.item.armRight) held.parent = figure.item.armRight }

    /// Poses it comes back to. Its own left is on the left of the picture when it faces it.
    readonly property var stand: ({ legLeft: 0, legRight: 0, armLeft: 0, armRight: 0, head: 0, lean: 0, lift: 0, fall: 0 })

    /// The model's measures: its height and the length of its legs from the hip, in its units
    readonly property real high: 4.137
    readonly property real legLength: 0.94
    readonly property real k: tall / high
    /// The swing of a step, its time, and the length of a step this gives without the feet
    /// sliding, in units of the scene
    readonly property real swing: 26
    readonly property real stepTime: 0.45
    readonly property real stride: 2 * legLength * Math.sin(swing * Math.PI / 180) * k

    /// Does these steps one after another, after whatever it is doing now; `done` is called after
    /// the last one. A step is one of
    ///   { pose: { armRight: 90, … }, ms: 400, ease: "out" }   go to a pose (what it leaves out
    ///                                                          stays as it is)
    ///   { hold: 1200 }                                         stand still that long
    ///   { walk: [x, z] }                                       turn that way and walk there
    ///   { turn: degrees }  or  { face: [x, z] }  or  { side: [x, z] }
    ///                                                          turn to a heading, so that its
    ///                                                          plate faces a place, or so that
    ///                                                          its +x (where it points) does
    ///   { call: function }                                     do something meanwhile
    function run(steps, done) {
        queue = queue.concat(steps, done ? [{ call: done }] : [])
    }
    /// Forgets what it was about to do and stops where it is: a walk ends on the spot, a move
    /// is left where it got to
    function stop() {
        queue = []
        step = null
    }
    /// The heading at which its plate faces a place, and the one at which its +x points there,
    /// both kept off the two headings at which the camera sees the plate on edge
    function faceTo(x, z) { return keep(Math.atan2(x - position.x, z - position.z) * 180 / Math.PI) }
    function sideTo(x, z) { return keep(Math.atan2(-(z - position.z), x - position.x) * 180 / Math.PI) }
    function keep(h) {
        for (const edge of [toCamera + 90, toCamera - 90]) {
            const d = wrap(h - edge)
            if (Math.abs(d) < 28) return edge + (d < 0 ? -28 : 28)
        }
        return h
    }
    function wrap(a) { return ((a % 360) + 540) % 360 - 180 }
    /// Calls `f` once, after the bindings of this moment have settled (and never once this is
    /// gone, as Qt.callLater might)
    // Started only when not already waiting, so that a value which changes every frame
    // cannot put it off for ever
    function soon(f) { later.then = f; if (!later.running) later.start() }
    Timer { id: later; interval: 0; property var then: null; onTriggered: if (then) then() }

    property var queue: []
    property var step: null
    // The pose a move starts from, and how far it is
    property var from: null
    property real t: 0

    function begin() {
        while (queue.length > 0) {
            const s = queue[0]
            queue = queue.slice(1)
            if (s.call) { s.call(); continue }
            if (s.face || s.side) {
                const h = s.face ? faceTo(s.face[0], s.face[1]) : sideTo(s.side[0], s.side[1])
                return start({ turn: h, ms: s.ms })
            }
            if (s.walk) {
                const dx = s.walk[0] - position.x, dz = s.walk[1] - position.z, d = Math.hypot(dx, dz)
                if (d < 0.5) continue
                // Turned that way first, unless it already is
                const h = Math.atan2(-dz, dx) * 180 / Math.PI
                if (!front && Math.abs(wrap(h - heading)) > 4) {
                    queue = [s].concat(queue)
                    return start({ turn: h })
                }
                return start({ walk: s.walk, x0: position.x, z0: position.z, dist: d, steps: Math.max(1, Math.round(d / stride)) })
            }
            return start(s)
        }
        step = null
    }
    function start(s) {
        t = 0
        if (s.turn !== undefined) {
            const d = front ? 0 : wrap(s.turn - heading)
            s = { turn: heading + d, h0: heading, ms: s.ms || 260 + Math.abs(d) * 2.4 }
        }
        from = { legLeft: legLeft, legRight: legRight, armLeft: armLeft, armRight: armRight, head: head, lean: lean, lift: lift, fall: fall }
        step = s
    }
    function ease(kind, x) {
        if (kind === "out") return 1 - Math.pow(1 - x, 3)
        if (kind === "in") return x * x * x
        if (kind === "back") { const c = 1.6; return 1 + (c + 1) * Math.pow(x - 1, 3) + c * Math.pow(x - 1, 2) }
        return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2
    }
    function tick(dt) {
        if (!step) { begin(); if (!step) return }
        const s = step
        // Under less motion it is there at once; a wait stays a wait
        t += ApStyle.calm && s.hold === undefined ? 1e6 : dt
        if (s.pose) {
            const f = ease(s.ease, Math.min(1, t * 1000 / (s.ms || 400)))
            for (const key in s.pose) man[key] = from[key] + (s.pose[key] - from[key]) * f
            if (t * 1000 >= (s.ms || 400)) begin()
        } else if (s.hold !== undefined) {
            if (t * 1000 >= s.hold) begin()
        } else if (s.turn !== undefined) {
            const f = ease("", Math.min(1, t * 1000 / s.ms))
            heading = s.h0 + (s.turn - s.h0) * f
            if (t * 1000 >= s.ms) begin()
        } else if (s.walk) {
            // So many steps that each is about as long as the legs make it; the body goes on
            // evenly and the legs are together again when it arrives
            const total = s.steps * stepTime
            const u = Math.min(1, t / total)
            position = Qt.vector3d(s.x0 + (s.walk[0] - s.x0) * u, 0, s.z0 + (s.walk[1] - s.z0) * u)
            const w = Math.sin(Math.PI * u * s.steps)
            const a = swing * w
            legLeft = a
            legRight = -a
            armLeft = -0.55 * a
            armRight = 0.55 * a
            lift = -legLength * (1 - Math.cos(a * Math.PI / 180)) / high
            lean = 3 * Math.min(1, u * s.steps, (1 - u) * s.steps * 2)
            if (u >= 1) begin()
        } else begin()
    }
    FrameAnimation {
        running: man.live && man.busy
        onTriggered: man.tick(Math.min(frameTime, 0.05))
    }

    eulerRotation.y: front ? toCamera : heading

    // The figure is loaded only when its file is there, so that where it is not installed the
    // card below stands in without a warning
    FileView { id: there; path: man.model.replace(/^file:\/\//, ""); blockLoading: true; printErrors: false }

    // The figure, fallen over backwards about its heels as far as `fall` says
    Node {
        eulerRotation.x: -man.fall
        visible: figure.status === Loader3D.Ready
        Node {
            y: man.lift * man.tall
            scale: Qt.vector3d(man.k, man.k, man.k)
            Loader3D {
                asynchronous: true
                id: figure
                source: man.model
                active: man.model !== "" && there.text() !== ""
                onLoaded: man.hold()
            }
        }
    }
    // Its joints, once it is there (ApertureAssets/import.sh names them)
    component Joint: Binding { property: "eulerRotation"; when: figure.status === Loader3D.Ready }
    Joint { target: figure.item ? figure.item.legLeft : null; value: Qt.vector3d(0, 0, man.legLeft) }
    Joint { target: figure.item ? figure.item.legRight : null; value: Qt.vector3d(0, 0, man.legRight) }
    Joint { target: figure.item ? figure.item.armLeft : null; value: Qt.vector3d(0, 0, man.armLeft) }
    Joint { target: figure.item ? figure.item.armRight : null; value: Qt.vector3d(0, 0, man.armRight) }
    Joint { target: figure.item ? figure.item.body : null; value: Qt.vector3d(0, 0, -man.lean) }
    Joint { target: figure.item ? figure.item.head : null; value: Qt.vector3d(0, 0, -man.head) }

    // Without the model: the drawn pictogram on a card turned to the camera, in the pose of its
    // kind nearest to this one, and its shadow. Not while the model is only on its way: that is
    // a moment, and the card is a picture and two materials more for each of them
    Loader3D {
        active: man.model === "" || there.text() === "" || figure.status === Loader3D.Error
        sourceComponent: card
    }
    Component { id: card; Node {
        eulerRotation.y: -(man.front ? man.toCamera : man.heading)
        Model {
            source: "#Cylinder"
            position: Qt.vector3d(0, 0.6, 0)
            scale: Qt.vector3d(man.tall * 0.0037, 0.004, man.tall * 0.0037)
            castsShadows: false
            materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting; baseColor: Qt.rgba(0, 0, 0, 0.22); alphaMode: PrincipledMaterial.Blend }
        }
        Node {
            eulerRotation: man.facing
            Model {
                source: "#Rectangle"
                position: Qt.vector3d(0, man.tall * 0.5 * 200 / 190, 0)
                scale: Qt.vector3d(man.tall / 95, man.tall / 95, 1)
                castsShadows: false
                materials: PrincipledMaterial {
                    lighting: PrincipledMaterial.NoLighting
                    alphaMode: PrincipledMaterial.Blend
                    baseColorMap: Texture {
                        sourceItem: Item {
                            width: 200; height: 200
                            ApMan {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                size: 190
                                pose: Math.min(man.armLeft, -man.armRight) < -120 ? "cheer"
                                    : Math.abs(man.armRight) > 25 && Math.abs(man.armLeft) > 25 ? "shrug"
                                    : Math.abs(man.legLeft) > 8 ? "walk" : "stand"
                                mirrored: Math.cos((man.heading - man.toCamera) * Math.PI / 180 + Math.PI / 2) > 0
                                fill: "#141618"
                                stroke: "#141618"
                            }
                        }
                    }
                }
            }
        }
    } }
}
