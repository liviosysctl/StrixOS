// The staff in the house (ApScene3D): one employee in front of every room (ApPerson3D), who walks
// up and down before it and stands about, and does what the people of the investment films do
// when something happens, in this order:
//   the stage marks a machine of    turns to it and points at it while the mark is up
//   the room
//   a machine of the room is down   goes in to it, throws up both arms, and stands before it,
//                                   scratching its head or shrugging now and then, until it
//                                   runs again
//   the turret rides past           (along the conveyor) puts both hands up until it is by
//   the conveyor runs               (along it) stops and watches it; the one nearest to its
//                                   housing goes over to the mouth of it
// Nobody walks before another's room, so no two of them stand in the same place (`lanes` of
// ApScene says who walks where), and the one a note points at stays where it points. The rooms
// and their people stay as they are while the data changes, as long as there are as many rooms.
import QtQuick
import QtQuick3D

Repeater3D {
    id: staff

    required property var scene
    /// The conveyor (ApBelt3D), or null while it is not there yet
    property var belt: null
    property real s: 100
    property bool live: true
    /// How many of them are there already: they come one after the other
    property int here: 0

    model: Math.min(here, scene.lanes.length)
    ApPerson3D {
        id: worker
        required property int index
        readonly property var way: staff.scene.lanes[index] || { a: 0, b: 0, z: 0, room: { u: 0, v: 0, w: 1, row: 0 } }
        readonly property var room: way.room
        readonly property real s: staff.s
        model: staff.scene.humanModel
        tall: 1.15 * s
        live: staff.live
        toCamera: 45
        facing: Qt.vector3d(-35.264, 45, 0)
        /// Where it walks: up and down the street before its room, from `a` to `b`
        readonly property real lane: way.z
        readonly property real a: way.a
        readonly property real b: way.b
        readonly property bool byBelt: room.row === staff.scene.plan.rows - 1
        function mine(box) { return !!box && box.u >= room.u && box.u < room.u + room.w && Math.abs(box.v - room.v - staff.scene.pad) < 0.01 }
        /// What happens that concerns it
        readonly property var down: staff.scene.boxes.find(x => x.state === "down" && mine(x)) || null
        readonly property var marked: { const f = ApStage.focus; const x = f ? staff.scene.find(f.machine) : null; return mine(x) ? x : null }
        readonly property bool turret: byBelt && !!staff.belt && staff.belt.riding && Math.abs(0.1 + staff.belt.rides - position.x / s) < 1.3
        readonly property bool watching: byBelt && !!staff.belt && staff.belt.runs
        /// The first of the people along the conveyor goes to the housing
        readonly property bool first: byBelt && staff.scene.lanes.findIndex(l => l.room.row === room.row) === index
        readonly property string mode: marked ? "point" : down ? "down" : turret ? "hands" : watching ? "watch" : "about"
        onModeChanged: soon(plan)
        Component.onCompleted: {
            position = Qt.vector3d(a * s, 0, lane * s)
            heading = b < a ? 180 : 0
            plan()
        }
        // The rooms were arranged anew (more or fewer rows, another machine): it is where it
        // belongs now, not where its room was. The same rooms told once more move nobody
        readonly property string spot: [a, b, lane, room.u, room.v, room.w].join(" ")
        onSpotChanged: {
            stop()
            position = Qt.vector3d(a * s, 0, lane * s)
            soon(plan)
        }

        // Back to standing straight, if it is not
        function rest() {
            const p = [legLeft, legRight, armLeft, armRight, head, lean, lift * 100, fall]
            return p.some(v => Math.abs(v) > 0.5) ? [{ pose: stand, ms: 450 }] : []
        }
        // Out of its room onto the street, if it is in there
        function out() { return Math.abs(position.z - lane * s) > 2 ? [{ walk: [position.x, lane * s] }] : [] }
        function plan() {
            stop()
            if (mode === "down") {
                const x = (down.u + 0.5) * s, z = (down.v + 1.4) * s
                // Only who comes to it is alarmed; who is there already goes on fretting
                if (Math.hypot(position.x - x, position.z - z) < 2)
                    run(rest().concat([{ turn: 180 }, { hold: 1500 }]), fret)
                else
                    run(rest().concat(out(), [{ walk: [x, lane * s] }, { walk: [x, z] }, { turn: 180 },
                        { hold: 250 }, { pose: { armLeft: -150, armRight: 150 }, ms: 320, ease: "out" }, { hold: 900 },
                        { pose: stand, ms: 520 }, { hold: 2200 }]), fret)
            } else if (mode === "point") {
                run(rest().concat([{ side: [(marked.u + 0.5) * s, (marked.v + 0.5) * s] }, { hold: 200 },
                    { pose: { armRight: 100 }, ms: 380, ease: "out" }, { hold: 1e9 }]))
            } else if (mode === "hands") {
                run(rest().concat(out(), [{ turn: 0, ms: 300 }, { pose: { armLeft: -172, armRight: 172, head: -6 }, ms: 260, ease: "out" }, { hold: 1e9 }]))
            } else if (mode === "watch") {
                // The one a note points at watches from there
                const there = first ? [{ walk: [1.5 * s, lane * s] }] : []
                run(rest().concat(out(), there, [{ turn: 0 }, { hold: 1e9 }]))
            } else
                run(rest().concat(out()), about)
        }
        // Up and down the street, standing a while at either end; now and then it looks out of
        // the picture or into its room meanwhile
        function about() {
            if (mode !== "about") return
            const x = Math.abs(position.x - a * s) < Math.abs(position.x - b * s) ? b : a
            const look = Math.random()
            const idle = look < 0.25 ? [{ turn: 45 }, { hold: 1600 + Math.random() * 1400 }]
                : look < 0.4 ? [{ turn: 180 }, { hold: 1400 + Math.random() * 1200 }] : []
            run([{ walk: [x * s, lane * s] }, { hold: 900 + Math.random() * 1400 }].concat(idle, [{ hold: 600 + Math.random() * 1200 }]), about)
        }
        // Before its machine that is down: it scratches its head, or turns round to whoever
        // looks and shrugs, and back to the machine
        function fret() {
            if (mode !== "down") return
            const turn = Math.random() < 0.35
            run((turn ? [{ turn: 45 }, { pose: { armLeft: -38, armRight: 38, head: -8 }, ms: 380, ease: "out" }, { hold: 1300 },
                    { pose: stand, ms: 420 }, { hold: 500 }, { turn: 180 }]
                : [{ pose: { armRight: 165, head: 10 }, ms: 520 }, { hold: 1500 }, { pose: stand, ms: 480 }])
                .concat([{ hold: 3500 + Math.random() * 3000 }]), fret)
        }
    }
}
