// The conveyor before the house (ApScene3D). It stands still and empty; while something loads (a
// machine restarts, GLaDOS thinks) it runs and crates come out of the housing at its start, one
// after another. Now and then it runs for a turret that rides past. Whatever reaches the end goes
// over the last roller, tips and falls into the hatch past it, which is open as long as things
// arrive. Everything on the belt moves with `run`, so nothing on it is faster or slower than the
// belt; when the load is done the belt runs until it is empty.
import QtQuick
import QtQuick3D

Node {
    id: belt

    required property var scene
    property real s: 100
    /// The material of all that is painted (ApScene3D)
    property var paint: null
    property bool live: true

    readonly property real len: scene.plan.maxU - 1.35
    readonly property real z0: scene.plan.maxV - scene.belt / 2 - 0.1
    /// How fast the belt runs, in sides of a machine a second: as unhurried as a real conveyor
    readonly property real speed: 0.4
    /// The height of the belt and the radius of its rollers
    readonly property real top: 0.29
    readonly property real roller: 0.145
    /// The shaft of the hatch, inside its walls: along the belt from just past its end roller
    /// (a0, a1), and across it (half of its width); and in the coordinates of the house with its
    /// walls, for the base around it (`hole`)
    readonly property real a0: len + 0.02
    readonly property real a1: len + 1.1
    readonly property real half: 0.24
    readonly property rect hole: Qt.rect(0.1 + a0 - 0.01, z0 - half - 0.01, a1 - a0 + 0.02, 2 * half + 0.02)
    /// Crates are sent while something loads
    readonly property bool sends: scene.busy && !ApStyle.calm
    readonly property bool runs: sends || rider.on || carried > 0
    /// The turret that rides past: whether it is seen, and how far along the belt it is
    readonly property bool riding: rider.visible
    readonly property real rides: rider.at[0]
    /// How far the belt has run, in sides of a machine
    property real run: 0
    FrameAnimation {
        running: belt.runs && belt.live
        onTriggered: {
            belt.run += belt.speed * Math.min(frameTime, 0.1)
            // The falls are worked out a little in every frame, never more than one at once
            if (rider.work) {
                rider.fell = rider.work(300)
                if (rider.fell) rider.work = null
            } else if (belt.work) {
                belt.fell = belt.work(300)
                if (belt.fell) belt.work = null
            }
            belt.tend()
        }
    }
    onRunChanged: if (rider.pending) belt.go()
    position: Qt.vector3d(0.1 * s, 0, z0 * s)

    // ------------------------------------------------------------------ What stands still
    /// The housing over its start, out of which comes what it carries: deep enough that nothing
    /// waiting inside is seen through its mouth
    readonly property var housing: ({ x0: -0.45, x1: 0.85, h: 1.2, w: 0.4 })
    ApMesh3D {
        s: belt.s
        materials: belt.paint
        parts: belt.still(belt.len, belt.scene.baseH)
    }
    function still(len, deep) {
        const tray = "#4b4f54", dark = "#25282c", yellow = "#e8c53f"
        const out = [{ at: [len / 2, 0.115, 0], size: [len, 0.29, 0.62], colour: tray },
            { at: [len / 2, 0.275, 0], size: [len - 0.06, 0.03, 0.5], colour: dark }]
        // The rollers at its ends, the belt's height across
        for (const x of [0, len]) out.push({ tube: "z", at: [x, roller, 0], r: roller, long: 0.6, colour: "#666c75" })
        const h = housing, mid = (h.x0 + h.x1) / 2, long = h.x1 - h.x0
        out.push({ at: [mid, h.h - 0.025, 0], size: [long, 0.05, h.w * 2], colour: tray })
        for (const side of [-1, 1]) out.push({ at: [mid, (h.h - 0.08) / 2, side * (h.w - 0.03)], size: [long, h.h - 0.02, 0.06], tiled: true, sides: "trflkb" })
        out.push({ at: [h.x0 + 0.03, (h.h - 0.05) / 2, 0], size: [0.06, h.h - 0.05, h.w * 2 - 0.12], colour: dark })
        // The dark inside, on the wall one looks at through the mouth
        out.push({ at: [mid - 0.01, (h.h - 0.05) / 2, -h.w + 0.065], size: [long - 0.04, h.h - 0.05, 0.01], colour: dark })
        // Its mouth, painted like every edge something comes over
        out.push({ at: [h.x1 + 0.004, h.h - 0.07, 0], size: [0.008, 0.04, h.w * 2 - 0.12], colour: yellow })
        for (const side of [-1, 1]) out.push({ at: [h.x1 + 0.004, (h.h - 0.05) / 2, side * (h.w - 0.08)], size: [0.008, h.h - 0.05, 0.04], colour: yellow })
        // The shaft of the hatch in the base: dark walls, a yellow edge
        const m = (a0 + a1) / 2, l = a1 - a0
        for (const side of [-1, 1]) {
            out.push({ at: [m + side * (l / 2 + 0.005), -0.03 - deep / 2, 0], size: [0.01, deep, half * 2], colour: "#3a3e44", sides: "trflkb" })
            out.push({ at: [m, -0.03 - deep / 2, side * (half + 0.005)], size: [l + 0.02, deep, 0.01], colour: "#3a3e44", sides: "trflkb" })
            out.push({ at: [m + side * (l / 2 + 0.03), -0.028, 0], size: [0.04, 0.004, half * 2 + 0.1], colour: yellow })
            out.push({ at: [m, -0.028, side * (half + 0.03)], size: [l + 0.1, 0.004, 0.04], colour: yellow })
        }
        out.push({ at: [m, -0.025 - deep, 0], size: [l, 0.01, half * 2], colour: "#0b0c0e" })
        return out
    }
    // The slats of the belt, evenly spaced: all of them move on by less than the way to the next
    // one, where they are again as they were
    ApMesh3D {
        readonly property real span: belt.len - 0.04
        readonly property int count: Math.max(1, Math.round(span / 0.5))
        s: belt.s
        x: belt.run % (span / count) * belt.s
        materials: belt.paint
        castsShadows: false
        parts: Array.from({ length: count }, (_, i) => ({ at: [0.02 + i * span / count, 0.293, 0], size: [0.04, 0.006, 0.5], colour: "#3b3f45", sides: "t" }))
    }

    // ------------------------------------------------------------------ The crates
    // While something loads, one comes out of the housing every 1.9 of the belt, and the turret
    // keeps that distance too, so that it is down before the next arrives; each rides to the end
    // and goes down the hatch the way the turret does (ApFall, worked out once for all of them)
    readonly property real crate: 0.38
    /// Where a crate starts in the housing, and how far it is carried until its front is at the
    /// end of the belt
    readonly property real crateStart: 0
    readonly property real crateReach: len - 0.02 - crate / 2 - crateStart
    /// How many crates are on their way, and where the belt was when the last one set off
    property int carried: 0
    property real sent: -1e9
    property var fell: null
    property var work: null
    ApFall { id: physics; conveyor: belt; unit: rider.unit; crate: belt.crate; deep: belt.scene.baseH }
    /// Nothing carried is near that place of the belt
    function clear(x) {
        for (let i = 0; i < crates.count; i++) {
            const c = crates.objectAt(i)
            if (c && !isNaN(c.from) && Math.abs(crateStart + run - c.from - x) < 1.0) return false
        }
        return true
    }
    /// Where a body is `t` seconds into a fall: [x, y, radians]
    function sample(f, t) {
        const p = f.path, i = t * 120, k = Math.min(p.length - 2, Math.floor(i)), w = Math.min(1, i - k)
        return [len + p[k][0] + (p[k + 1][0] - p[k][0]) * w, p[k][1] + (p[k + 1][1] - p[k][1]) * w, p[k][2] + (p[k + 1][2] - p[k][2]) * w]
    }
    // Every frame the belt runs: send the next crate, take back the ones that are gone, and keep
    // the hatch open while anything is less than four seconds from the end or still falling
    function tend() {
        if (sends && run - sent >= 1.9 && (isNaN(rider.from) || Math.abs(rider.at[0] - crateStart) >= 1.9)) {
            for (let i = 0; i < crates.count; i++) {
                const c = crates.objectAt(i)
                if (c && isNaN(c.from)) {
                    c.from = run
                    sent = run
                    carried += 1
                    if (!fell && !work) work = physics.fall(physics.crateBody())
                    break
                }
            }
        }
        let wanted = rider.fell !== null && rider.since >= -4 && rider.since <= rider.fell.hidden + 0.3
        for (let i = 0; i < crates.count; i++) {
            const c = crates.objectAt(i)
            if (!c || isNaN(c.from)) continue
            if (fell && c.since > fell.hidden + 0.4) {
                c.from = NaN
                carried -= 1
            } else if (c.since >= -4) wanted = true
        }
        hatch.wanted = wanted
    }
    Repeater3D {
        id: crates
        model: Math.ceil(belt.len / 1.9) + 3
        Node {
            id: crate
            required property int index
            /// Where the belt was when it set off, or NaN while it waits in the housing
            property real from: NaN
            readonly property bool on: !isNaN(from)
            readonly property real since: on ? (belt.run - from - belt.crateReach) / belt.speed : -1e9
            readonly property var at: !on ? [0, 0, 0]
                : !belt.fell || since <= 0 ? [belt.crateStart + belt.run - from, belt.top, 0] : belt.sample(belt.fell, since)
            visible: on && (!belt.fell || since < belt.fell.hidden)
            position: Qt.vector3d(at[0] * belt.s, at[1] * belt.s, 0)
            eulerRotation.z: at[2] * 180 / Math.PI
            ApMesh3D {
                id: body
                readonly property bool grey: crate.index % 3 === 1
                s: belt.s
                materials: belt.paint
                // Made when the belt first carries it
                property bool made: false
                Connections { target: crate; function onOnChanged() { body.made = true } }
                parts: !made ? [] : [{ at: [0, belt.crate / 2, 0], size: [belt.crate, belt.crate, belt.crate], colour: grey ? "#d9dce1" : "#f4f5f7", sides: "trflkb" },
                    { at: [0, belt.crate / 2, belt.crate / 2 + 0.002], size: [0.2, 0.2, 0.004], colour: grey ? String(ApStyle.theme) : "#ff8a3c", sides: "f" }]
            }
        }
    }

    // ------------------------------------------------------------------ The hatch
    // Two leaves hinged at the long sides of the shaft that fall open into it before the turret
    // comes and are pushed shut after it
    Node {
        id: hatch
        x: (belt.a0 + belt.a1) / 2 * belt.s
        /// Something is on its way down: the leaves fall open (and knock against the walls of the
        /// shaft); when nothing is any more, they are pushed shut, harder and harder, meet and
        /// spring back twice
        property bool wanted: false
        /// How far the leaves hang down, in degrees: 0 shut, 90 against the walls
        property real open: 0
        onWantedChanged: {
            if (wanted) {
                shutting.stop()
                drop.duration = 450 * Math.sqrt(Math.max(0, 1 - open / 90))
                opening.restart()
            } else {
                opening.stop()
                push.duration = 400 * Math.sqrt(Math.max(0, open / 90))
                shutting.restart()
            }
        }
        SequentialAnimation {
            id: opening
            NumberAnimation { id: drop; target: hatch; property: "open"; to: 90; easing.type: Easing.InQuad }
            // Heard when the leaves meet the walls of the shaft
            ScriptAction { script: ApStage.sound("hatch") }
            NumberAnimation { target: hatch; property: "open"; to: 82; duration: ApStyle.ms(150); easing.type: Easing.OutQuad }
            NumberAnimation { target: hatch; property: "open"; to: 90; duration: ApStyle.ms(150); easing.type: Easing.InQuad }
        }
        SequentialAnimation {
            id: shutting
            NumberAnimation { id: push; target: hatch; property: "open"; to: 0; easing.type: Easing.InQuad }
            ScriptAction { script: ApStage.sound("hatch") }
            NumberAnimation { target: hatch; property: "open"; to: 6; duration: ApStyle.ms(80); easing.type: Easing.OutQuad }
            NumberAnimation { target: hatch; property: "open"; to: 0; duration: ApStyle.ms(80); easing.type: Easing.InQuad }
            NumberAnimation { target: hatch; property: "open"; to: 1.5; duration: ApStyle.ms(50); easing.type: Easing.OutQuad }
            NumberAnimation { target: hatch; property: "open"; to: 0; duration: ApStyle.ms(50); easing.type: Easing.InQuad }
        }
        Repeater3D {
            model: [-1, 1]
            ApMesh3D {
                required property real modelData
                readonly property real side: modelData
                readonly property real long: belt.a1 - belt.a0
                s: belt.s
                materials: belt.paint
                position: Qt.vector3d(0, -0.042 * belt.s, side * belt.half * belt.s)
                eulerRotation.x: -side * hatch.open
                parts: [{ at: [0, 0.006, -side * belt.half / 2], size: [long - 0.01, 0.012, belt.half - 0.004], colour: "#c9cdd3", sides: "trflkb" },
                    { at: [0, 0.0125, -side * belt.half / 2], size: [long - 0.12, 0.002, 0.04], colour: "#2a2d31", sides: "t" }]
            }
        }
    }

    // ------------------------------------------------------------------ The turret that rides past
    // It comes out of the housing, looks around on the way and opens its wings for a moment
    // halfway, finds nobody and closes them again. At the end the belt carries it over the last
    // roller; how it tips and falls from there is worked out once (ApFall).
    Node {
        id: rider
        /// Where the belt was when it set off, or NaN
        property real from: NaN
        /// It is to ride as soon as the place where it starts is free of crates
        property bool pending: false
        readonly property bool on: pending || !isNaN(from)
        /// How far it has been carried
        readonly property real d: isNaN(from) ? 0 : belt.run - from
        /// The height of its shell in sides of a machine, about the chest of a person, and what
        /// one unit of the figure is in them: the imported figure is 58.2 of its units from its
        /// feet to the top of its shell, its antenna 10 more
        readonly property real tall: 0.66
        readonly property real unit: tall / 58.2
        /// Where its feet start, inside the housing, and how far it is carried until its front
        /// feet are at the end of the belt, where the fall takes over
        readonly property real start: -0.05
        readonly property real reach: belt.len - 0.02 - 24.8 * unit - start
        /// Seconds since the fall took over (negative before)
        readonly property real since: on ? (d - reach) / belt.speed : -1e9
        /// The fall, once worked out: `path` and when it is out of sight (`hidden`); and while it
        /// is being worked out, what does that
        property var fell: null
        property var work: null
        /// Where its feet are and how far it has tipped forward: [x, y, radians]
        readonly property var at: !fell || since <= 0 ? [start + d, belt.top, 0] : belt.sample(fell, since)
        visible: !isNaN(from) && (!fell || since < fell.hidden)
        position: Qt.vector3d(at[0] * belt.s, at[1] * belt.s, 0)
        eulerRotation.z: at[2] * 180 / Math.PI

        // It is heard landing down there (the hatch makes its own sounds)
        property real was: -1e9
        onSinceChanged: {
            if (!fell || !on) return
            const t = since, was = rider.was
            rider.was = t
            const past = x => was < x && t >= x
            if (past(fell.hidden + 0.05)) belt.scene.dropped()
            if (t >= fell.hidden + 1.3) Qt.callLater(() => { rider.from = NaN; rider.was = -1e9 })
        }

        // It looks about and nods as it goes, quieter near both ends of the belt, and stands
        // still for the last stretch, so that it reaches the end as the fall has it
        readonly property real secs: d / belt.speed
        readonly property real calm: Math.max(0, Math.min(1, d / 1.0, (reach - d - 0.4) / 1.2))
        readonly property real look: 26 * Math.sin(secs * 2.1) * calm
        readonly property real nod: 7 * Math.sin(secs * 1.3 + 1.2) * calm
        property real wings: !isNaN(from) && Math.abs(secs - reach / belt.speed / 2) < 1.4 ? 1 : 0
        Behavior on wings { NumberAnimation { duration: ApStyle.ms(520); easing.type: Easing.OutBack; easing.overshoot: 1.4 } }
        readonly property var pose: [look, nod, wings]
        onPoseChanged: {
            const r = turret.rest
            // A figure without these parts (ApertureAssets/import.sh names them) only rides
            if (!r || !turret.item) return
            turret.item.yaw.rotation = r.yaw.times(Quaternion.fromEulerAngles(0, look, 0))
            turret.item.pitch.rotation = r.pitch.times(Quaternion.fromEulerAngles(nod, 0, 0))
            turret.item.wingL.x = r.left - 7.2 * wings
            turret.item.wingR.x = r.right + 7.2 * wings
        }
        Loader3D {
            id: turret
            asynchronous: true
            visible: turretMaps.ready
            eulerRotation.y: 90
            source: belt.scene.turretModel
            // Not before it first rides: that is minutes away, or never
            active: belt.scene.turretModel !== "" && wanted
            property bool wanted: false
            // The figure's own units to the house's: its root scales them by 0.0229358
            readonly property real size: rider.unit * belt.s / 0.0229358
            scale: Qt.vector3d(size, size, size)
            /// How its parts stand when nothing moves them
            property var rest: null
            onLoaded: {
                if (!item.yaw || !item.pitch || !item.wingL || !item.wingR) return
                const copy = q => Qt.quaternion(q.scalar, q.x, q.y, q.z)
                rest = { yaw: copy(item.yaw.rotation), pitch: copy(item.pitch.rotation), left: item.wingL.x, right: item.wingR.x }
            }
        }
        ApSoftMaps { id: turretMaps; figure: turret.item; file: turret.source }
    }
    /// The turret rides now, unless it already does
    function ride() {
        if (rider.on || scene.turretModel === "") return
        turret.wanted = true
        if (!rider.fell && !rider.work) rider.work = physics.fall(physics.turretBody())
        rider.pending = true
        go()
    }
    function go() {
        if (turret.status === Loader3D.Error) rider.pending = false
        if (!rider.pending || !turretMaps.ready || !clear(rider.start)) return
        rider.was = -1e9
        rider.from = run
        rider.pending = false
    }
    Timer {
        // Somewhere between four and twelve minutes
        interval: 240000 + Math.random() * 480000
        running: belt.live && belt.scene.turretModel !== ""
        repeat: true
        onTriggered: { interval = 240000 + Math.random() * 480000; belt.ride() }
    }
    Connections {
        target: belt.scene
        function onRideNow() { belt.ride() }
    }
    Component.onCompleted: if (scene.rideWanted) { scene.rideWanted = false; ride() }
}
