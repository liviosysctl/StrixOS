// The machines of the building in three dimensions (ApScene3D): white cabinets with a vent, a
// lamp and a bar that rises with their load; orange with a lamp over them when they are down,
// grey when nothing watches them, a ghost when they are only planned. All that stand are one
// solid, their lights another, their names a third (ApMesh3D, ApLabels3D), made again only when
// one of them changes.
// One that restarts goes through the floor: a blue portal opens under it and it drops in; the
// portal turns orange, and it is flung up out of it, upside down, turns over in the air and
// lands on its feet where it stood. Its lamp is amber while it is away and as long as it
// restarts, and it goes round again until it runs. For that time it is a figure of its own.
import QtQuick
import QtQuick3D

Node {
    id: machines

    required property var scene
    property real s: 100
    property var paint: null
    property bool live: true
    /// Pixels of a name's picture for one side of a machine
    readonly property real sharp: Math.max(64, Math.min(192, Math.ceil(scene.plan.k / 16) * 32))

    /// What is to be seen of the machines, as text: the boxes are new objects every time the
    /// data comes, but mostly nothing in them is new
    readonly property string key: JSON.stringify(scene.boxes.map(b => {
        const a = b.asset
        return { name: b.short, u: b.u + 0.5, v: b.v + 0.5, state: b.state,
            again: ["restarting", "starting", "updating", "rebooting"].includes(a.status || a.state || "") || a === wanted
                || ApInstances.busy !== null && ApInstances.busy.what === "restart" && ApInstances.busy.name === b.name }
    }))
    /// The machine the stage restarts
    readonly property var wanted: ApStage.load && ApStage.load.kind === "restart" ? (scene.find(ApStage.load.machine || "") || {}).asset || null : null
    readonly property var list: JSON.parse(key)
    /// How busy they are, by their names, from 0 to 1: the one thing that is new every few
    /// seconds. Only the lights are made again for it
    readonly property string busy: JSON.stringify(scene.boxes.map(b => [b.short, Math.round(Math.min(100, b.asset.monitoring && b.asset.monitoring.cpu || 0)) / 100]))
    readonly property var loads: { const out = {}; for (const [name, load] of JSON.parse(busy)) out[name] = load; return out }
    /// Those that are on their way through the floor just now, by their names
    property var away: ({})
    function gone(name, on) { const a = Object.assign({}, away); if (on) a[name] = true; else delete a[name]; away = a }

    // ------------------------------------------------------------------ What a cabinet is made of
    /// Its body, in sides of a machine from the middle of its foot
    function cabinet(state, all) {
        // One that is down glows, most where the light does not reach
        const glows = [["t", 1, 0.444, 0.091], ["r", 2.084, 0.679, 0.072], [all ? "flkb" : "fl", 1.208, 0.503, 0.093]]
        const body = c => ({ at: [0, 0.5, 0], size: [0.92, 1, 0.92], colour: c, sides: all ? "trflkb" : "trfl" })
        return (state === "down" ? glows.map(g => Object.assign(body(Qt.vector4d(g[1], g[2], g[3], 1)), { sides: g[0] }))
            : [body(state === "up" ? "#f4f5f7" : "#c9cdd3")]).concat([
            // The vent on its front, and the slot of its bar on its side
            { at: [0, 0.3, 0.465], size: [0.66, 0.3, 0.02], colour: "#3c4046", sides: "trfl" },
            { at: [0, 0.78, 0.465], size: [0.66, 0.05, 0.02], colour: "#3c4046", sides: "trfl" },
            { at: [0.465, 0.45, 0.18], size: [0.02, 0.7, 0.16], colour: "#30343a", sides: "trfl" }])
            // What the lamp stands on that says from afar that it is down
            .concat(state === "down" ? [{ at: [0, 1.22, 0], size: [0.03, 0.44, 0.03], colour: "#4b4f54" }] : [])
    }
    /// What shines on it: the bar of its load, its lamp, and the one over it when it is down
    function lights(state, load, amber) {
        const out = [], high = 0.7 * Math.max(0.06, load)
        if (state === "up") out.push({ at: [0.47, 0.1 + high / 2, 0.18], size: [0.02, high, 0.12], colour: "#74eee7", sides: "trf" })
        out.push({ at: [0.47, 0.88, -0.22], size: [0.02, 0.06, 0.06], colour: amber ? "#ffc24d" : state === "down" ? "#ff7a2c" : state === "up" ? "#7bf0ab" : "#8a9099", sides: "trf" })
        if (state === "down") out.push({ tube: "y", at: [0, 1.48, 0], r: 0.09, long: 0.13, colour: "#ff6a1a" })
        return out
    }
    /// How many go by the same word: only those need their number to be told apart
    readonly property var alike: { const out = {}; for (const m of list) { const w = m.name.split("-")[0]; out[w] = (out[w] || 0) + 1 } return out }
    /// Its name on its top: the word of what it does, as large as the top holds, and its number
    /// only where another goes by the same word. The whole name stands in the note under the pointer
    function label(m, x, z) {
        const parts = m.name.split("-"), h = 1.006, e = 0.45
        return { word: parts[0] || "", number: alike[parts[0]] > 1 ? parts.slice(1).join("-") : "", letters: alike[parts[0]] > 1 ? 0.44 : 0.52, seen: m.state === "planned" ? 0.6 : 1,
            ink: m.state === "down" ? "#5a2000" : "#17191b", soft: m.state === "down" ? "#5a2000" : "#5a6068",
            face: [[x - e, h, z + e], [x + e, h, z + e], [x + e, h, z - e], [x - e, h, z - e]] }
    }
    function moved(parts, u, v) { return parts.map(p => Object.assign({}, p, { at: [p.at[0] + u, p.at[1], p.at[2] + v] })) }

    // ------------------------------------------------------------------ Those that stand
    readonly property var standing: list.filter(m => !away[m.name])
    ApMesh3D {
        s: machines.s
        materials: machines.paint
        parts: [].concat(...machines.standing.filter(m => m.state !== "planned").map(m => machines.moved(machines.cabinet(m.state, false), m.u, m.v)))
    }
    ApMesh3D {
        s: machines.s
        castsShadows: false
        materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting }
        parts: [].concat(...machines.standing.filter(m => m.state !== "planned").map(m => machines.moved(machines.lights(m.state, machines.loads[m.name] || 0, m.again), m.u, m.v)))
    }
    // The ghosts of those that are only planned. Their sides have the light painted on: glass that
    // is lit would be one more kind of material to compile, for a box or two
    ApMesh3D {
        s: machines.s
        castsShadows: false
        // Drawn before the names
        depthBias: 400
        materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting; alphaMode: PrincipledMaterial.Blend }
        parts: [].concat(...machines.standing.filter(m => m.state === "planned").map(m => [["t", 0.96], ["r", 0.62], ["f", 0.86]].map(l => (
            { at: [m.u, 0.5, m.v], size: [0.92, 1, 0.92], sides: l[0], colour: Qt.rgba(0.79 * l[1], 0.8 * l[1], 0.83 * l[1], 0.3) }))))
    }
    ApLabels3D {
        s: machines.s
        cell: Qt.size(0.9, 0.9)
        sharp: machines.sharp
        labels: machines.standing.map(m => machines.label(m, m.u, m.v))
    }

    // ------------------------------------------------------------------ The one that lights up
    // A machine that can be opened glows in a light orange under the pointer, and as long as its
    // panel is open: a skin of light over the cabinet, which leaves its name and its lamps to be
    // read, and a glow on the floor around it
    Node {
        id: glow
        readonly property var seat: machines.scene.lit !== "" ? machines.scene.seatOf(machines.scene.lit) : null
        /// It fades where it was when the pointer has gone on
        property real u: 0
        property real v: 0
        onSeatChanged: if (seat) { u = seat.u + 0.5; v = seat.v + 0.5 }
        // (not while the machine is on its way through the floor: there is nothing to light up)
        property real on: seat && !machines.away[seat.short] ? 1 : 0
        Behavior on on { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
        visible: on > 0.01
        position: Qt.vector3d(u * machines.s, 0, v * machines.s)
        opacity: on
        component Light: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting; alphaMode: PrincipledMaterial.Blend }
        ApMesh3D {
            s: machines.s
            castsShadows: false
            // Before the names
            depthBias: 400
            materials: Light {}
            parts: [["t", 0.34], ["r", 0.5], ["f", 0.42]].map(l => ({ at: [0, 0.505, 0], size: [0.96, 1.01, 0.96], sides: l[0], colour: Qt.rgba(1, 0.58, 0.16, l[1]) }))
        }
        ApMesh3D {
            s: machines.s
            castsShadows: false
            depthBias: 500
            materials: Light {}
            parts: [0.72, 0.64, 0.57].map((r, i) => ({ at: [0, 0.012 + i * 0.002, 0], size: [2 * r, 0.004, 2 * r], sides: "t", colour: Qt.rgba(1, 0.55, 0.12, 0.16) }))
        }
    }

    // ------------------------------------------------------------------ Those that restart
    Repeater3D {
        // By their number: the same as long as there are as many, whatever the data says of them
        model: machines.list.length
        Node {
            id: machine
            required property int index
            readonly property var m: machines.list[index] || null
            readonly property bool restarting: !!m && m.again
            onRestartingChanged: if (restarting && !through.running && machines.live) through.start()
            Component.onCompleted: if (restarting && machines.live) through.start()
            /// How far it is below (or over) where it stands, and how far it has turned over
            property real drop: 0
            property real flip: 0
            /// It is its own figure, and no longer one of those that stand
            property bool away: false
            position: m ? Qt.vector3d(m.u * machines.s, 0, m.v * machines.s) : Qt.vector3d(0, 0, 0)
            /// The two portals in the floor under it, long enough for it to pass
            property bool blue: false
            property bool orange: false
            SequentialAnimation {
                id: through
                onFinished: if (machine.restarting && machines.live) through.start()
                    else { machines.gone(machine.name, false); landed.restart() }
                ScriptAction { script: { landed.stop(); machine.away = true; machine.blue = true; machines.scene.sounded("open") } }
                // It stands twice in the same place for a moment, so that it is never not there
                PauseAnimation { duration: 220 }
                ScriptAction { script: { machine.name = machine.m ? machine.m.name : ""; machines.gone(machine.name, true) } }
                PauseAnimation { duration: 300 }
                // Down, as anything falls
                NumberAnimation { target: machine; property: "drop"; to: -1.2; duration: 630; easing.type: Easing.InQuad }
                ScriptAction { script: { machine.flip = 180; machine.blue = false; machine.orange = true; machines.scene.sounded("open") } }
                PauseAnimation { duration: 440 }
                // Up out of orange as fast as it went in: it rises, turns over and comes down
                ParallelAnimation {
                    SequentialAnimation {
                        NumberAnimation { target: machine; property: "drop"; to: 0.32; duration: 690; easing.type: Easing.OutQuad }
                        NumberAnimation { target: machine; property: "drop"; to: 0; duration: 330; easing.type: Easing.InQuad }
                        NumberAnimation { target: machine; property: "drop"; to: 0.035; duration: 90; easing.type: Easing.OutQuad }
                        NumberAnimation { target: machine; property: "drop"; to: 0; duration: 90; easing.type: Easing.InQuad }
                    }
                    NumberAnimation { target: machine; property: "flip"; to: 360; duration: 1020; easing.type: Easing.InOutSine }
                    SequentialAnimation {
                        PauseAnimation { duration: 330 }
                        ScriptAction { script: machine.orange = false }
                    }
                }
                ScriptAction { script: { machine.flip = 0; machines.scene.sounded("land") } }
                PauseAnimation { duration: 1400 }
            }
            property string name: ""
            Timer { id: landed; interval: 220; onTriggered: machine.away = false }
            Loader3D {
                active: machine.away
                sourceComponent: Node {
                    ApPortal3D { eulerRotation.x: -90; size: 1.9 * machines.s; open: machine.blue }
                    ApPortal3D { eulerRotation.x: -90; size: 1.9 * machines.s; orange: true; open: machine.orange }
                    // What it looks like, turned about its middle
                    Node {
                        y: (0.5 + machine.drop) * machines.s
                        eulerRotation.x: machine.flip
                        Node {
                            y: -0.5 * machines.s
                            ApMesh3D { s: machines.s; materials: machines.paint; parts: machine.m ? machines.cabinet(machine.m.state, true) : [] }
                            ApMesh3D {
                                s: machines.s
                                castsShadows: false
                                materials: PrincipledMaterial { lighting: PrincipledMaterial.NoLighting }
                                parts: machine.m ? machines.lights(machine.m.state, machines.loads[machine.m.name] || 0, true) : []
                            }
                            ApLabels3D { s: machines.s; cell: Qt.size(0.9, 0.9); sharp: machines.sharp; labels: machine.m ? [machines.label(machine.m, 0, 0)] : [] }
                        }
                    }
                }
            }
        }
    }
}
