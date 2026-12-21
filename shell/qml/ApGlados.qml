// GLaDOS in three dimensions, hanging from above (ApSheet): the figure the import made
// (import.sh of ApertureAssets: a model with its joints, as a QML file) on its rig. She comes down when
// Aperture opens and is drawn up when it closes, turns her body and then her head to where
// `lookX`, `lookY` say (the pointer: -1 to 1 from left to right, 0 at her height to 1 at the foot
// of the screen), sways while idle, nods, and holds her head askew while she thinks. Every part
// follows with its own delay, so the whole of her moves.
// She is never just hanging there. Between the turns she makes moves of her own, picked by what
// she does (`mode`: idle, thinking, speaking, or listening to one of the staff): she turns her
// face to who sits before the screen, narrows the two flaps over her eye, blinks, lets the eye
// wander, tilts her head, leans in, rears up, shifts her weight. A word she says moves the disc
// that carries her eye. Whenever a motor of hers would be heard, `moved` says which
// (arm-s, arm-m, arm-l for her body, shutter for the flaps) and how large the move was.
// The model is not part of StrixOS: without it, or without Qt Quick 3D, `ready` stays false and
// the sheet shows the lens of the design system.
import QtQuick
import QtQuick3D

Item {
    id: g

    /// The QML file of the figure
    property url model
    property real lookX: 0
    property real lookY: 1
    /// She looks straight out of the screen at who sits there, and not to `lookX`, `lookY`: on
    /// the desktop, where she has come down to say something to him
    property bool front: false
    /// Where she looks then: the turn of body and head in which her eye meets the eye before
    /// the screen (found on the workbench GFront of the rig)
    readonly property real aimX: front ? 0.3 : lookX
    readonly property real aimY: front ? 0 : lookY
    /// How far her face is turned to him for that, on top of what her own moves do
    property real facing: front ? 1 : 0
    Behavior on facing { NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    /// She is down in the room; else drawn up out of sight
    property bool down: true
    /// idle, thinking, speaking or listening
    property string mode: "idle"
    /// How loud her voice is right now, 0 to 1, where that is known
    property real level: -1
    /// Nothing moves by itself: for a picture of one pose (call a move, then `settle`)
    property bool still: false
    readonly property bool ready: loader.status === Loader3D.Ready
    /// arm-s, arm-m, arm-l or shutter; size 0 to 1
    signal moved(string kind, real size)
    function nod() { nodding.restart(); sound("arm-s", 0.4) }

    // ---------------------------------------------------------------- her own moves
    // What she moves besides following the pointer, each on a spring: 0 is how she hangs
    property real face: 0
    property real eyeUp: 0
    property real eyeSide: 0
    property real lidTop: 0
    property real lidBottom: 0
    property real inner: 0
    property real shell: 0
    property real twist: 0
    property real lean: 0
    property real rear: 0
    property real tilt: 0
    readonly property var parts: ["face", "eyeUp", "eyeSide", "lidTop", "lidBottom", "inner", "shell", "twist", "lean", "rear", "tilt"]
    /// How stiff the spring of each part is, and how much it is damped: she is heavy, her eye is not
    readonly property var springs: ({
        face: [30, 8.6], eyeUp: [210, 23], eyeSide: [210, 23], lidTop: [460, 36], lidBottom: [460, 36], inner: [95, 14],
        shell: [58, 11], twist: [24, 7.6], lean: [30, 8.6], rear: [22, 7.4], tilt: [44, 10]
    })
    property var goal: ({ face: 0, eyeUp: 0, eyeSide: 0, lidTop: 0, lidBottom: 0, inner: 0, shell: 0, twist: 0, lean: 0, rear: 0, tilt: 0 })
    property var rate: ({ face: 0, eyeUp: 0, eyeSide: 0, lidTop: 0, lidBottom: 0, inner: 0, shell: 0, twist: 0, lean: 0, rear: 0, tilt: 0 })
    /// How she holds her eye when she does nothing: narrowed while she listens to the staff
    readonly property real lids: mode === "listening" ? 0.42 : mode === "thinking" ? 0.2 : 0
    onLidsChanged: { to("lidTop", lids); to("lidBottom", lids) }
    /// What is still to come of a move: [{ at, run }], in seconds of `clock`
    property var todo: []
    property real clock: 0
    property real voiced: 0
    property real quiet: 0
    property real loud: 0
    function to(part, value) { g.goal[part] = value }
    function later(ms, run) { g.todo.push({ at: g.clock + ms / 1000, run: run }) }
    function rnd(a, b) { return a + Math.random() * (b - a) }
    /// An angle held between the two stops of its joint
    function stop(angle, lo, hi) { return Math.max(lo, Math.min(hi, angle)) }
    function side() { return Math.random() < 0.5 ? -1 : 1 }
    /// A motor ran: whether it is heard is for who shows the figure to say (ApMotors)
    function sound(kind, size) {
        if (g.still || !g.down || g.drawn > 0.02 || !g.visible) return
        g.moved(kind, Math.max(0, Math.min(1, size)))
    }
    function settle() {
        for (const p of g.parts) { g[p] = g.goal[p]; g.rate[p] = 0 }
        g.bodyX = g.headX = g.aimX; g.bodyY = g.headY = g.aimY
        g.pose()
    }
    function blink() {
        to("lidTop", 1); to("lidBottom", 1)
        later(150, () => { to("lidTop", g.lids); to("lidBottom", g.lids) })
        sound("shutter", 0.4)
    }
    /// One move of hers
    function act(name) {
        if (name === "regard") {
            // She turns her face to who sits there, and looks
            to("face", 1); to("eyeUp", 1); to("inner", 0.5); to("lidTop", -0.4); to("lidBottom", -0.4)
            later(rnd(1500, 2600), () => { to("face", 0); to("eyeUp", 0); to("inner", 0); to("lidTop", g.lids); to("lidBottom", g.lids) })
            sound("arm-m", 0.6)
        } else if (name === "narrow") {
            // The flaps close on the eye and the eye sinks in its disc
            to("lidTop", 0.62); to("lidBottom", 0.55); to("inner", -0.25); to("eyeUp", -0.25)
            later(rnd(1000, 1900), () => { to("lidTop", g.lids); to("lidBottom", g.lids); to("inner", 0); to("eyeUp", 0) })
            sound("shutter", 0.5)
        } else if (name === "tilt") {
            to("tilt", side() * rnd(0.6, 1))
            later(rnd(1200, 2200), () => to("tilt", 0))
            sound("arm-s", 0.4)
        } else if (name === "scan") {
            const s = side()
            to("eyeSide", s); to("twist", s * 0.5)
            later(520, () => { to("eyeSide", -s); to("twist", -s * 0.4) })
            later(1150, () => { to("eyeSide", 0); to("twist", 0) })
            sound("arm-s", 0.5)
        } else if (name === "rise") {
            // She draws herself up
            to("rear", 1); to("shell", -0.7); to("eyeUp", 1)
            later(rnd(1300, 2000), () => { to("rear", 0); to("shell", 0); to("eyeUp", 0) })
            sound("arm-l", 0.8)
        } else if (name === "leanIn") {
            to("lean", 1); to("inner", 0.7); to("eyeUp", 0.8); to("lidTop", -0.3); to("lidBottom", -0.3)
            later(rnd(1300, 2100), () => { to("lean", 0); to("inner", 0); to("eyeUp", 0); to("lidTop", g.lids); to("lidBottom", g.lids) })
            sound("arm-l", 0.7)
        } else if (name === "shift") {
            // From one side to the other, as something heavy does that hangs
            const s = side()
            to("twist", s); to("tilt", -s * 0.35)
            later(rnd(1500, 2300), () => { to("twist", 0); to("tilt", 0) })
            sound("arm-m", 0.5)
        } else if (name === "stress") {
            // A word that counts: the disc with her eye dips and the eye ducks in it, wide
            to("inner", -0.8); to("eyeUp", -0.3); to("lidTop", -0.5); to("lidBottom", -0.5)
            later(170, () => { to("inner", 0.3); to("eyeUp", 0.25) })
            later(420, () => { to("inner", 0); to("eyeUp", 0); to("lidTop", g.lids); to("lidBottom", g.lids) })
            sound("arm-s", 0.45)
        } else if (name === "dismiss") {
            // She has heard enough of that
            // She turns away, and her eye looks aside and down
            const s = -1
            to("twist", s); to("shell", 0.8); to("eyeSide", s * 0.8); to("eyeUp", -0.3); to("lidTop", 0.75); to("lidBottom", 0.7)
            later(rnd(900, 1400), () => { to("twist", 0); to("shell", 0); to("eyeSide", 0); to("eyeUp", 0); to("lidTop", g.lids); to("lidBottom", g.lids) })
            sound("arm-m", 0.6)
        } else if (name === "startle") {
            to("rear", 0.7); to("lidTop", -0.5); to("lidBottom", -0.5); to("eyeUp", 0.7)
            later(700, () => { to("rear", 0); to("lidTop", g.lids); to("lidBottom", g.lids); to("eyeUp", 0) })
            sound("arm-m", 0.7)
        }
        // `hold` is to keep still
    }
    readonly property var moves: ({
        idle: { regard: 3, narrow: 2, tilt: 2, scan: 2.5, rise: 1, leanIn: 1.5, shift: 2, hold: 3 },
        thinking: { scan: 4, narrow: 2, tilt: 1, shift: 1, hold: 1 },
        speaking: { stress: 4, regard: 2, tilt: 1.5, leanIn: 1.5, narrow: 1.2, rise: 0.8, shift: 0.8, hold: 0.6 },
        listening: { narrow: 2, tilt: 2, dismiss: 1.2, scan: 1, hold: 3 }
    })
    function pick(moves) {
        let sum = 0
        for (const k in moves) sum += moves[k]
        let at = Math.random() * sum
        for (const k in moves) { at -= moves[k]; if (at <= 0) return k }
        return "hold"
    }
    Timer {
        id: beat
        running: g.visible && g.ready && !g.still && g.down && g.drawn < 0.05
        interval: 1400
        repeat: true
        onTriggered: {
            interval = g.mode === "speaking" ? g.rnd(900, 2000) : g.mode === "thinking" ? g.rnd(1100, 2200) : g.rnd(2400, 5200)
            if (Math.random() < (g.mode === "speaking" ? 0.25 : 0.4)) g.blink()
            g.act(g.pick(g.moves[g.mode] || g.moves.idle))
        }
    }
    // She begins a line with a look at who she says it to, and looks up when one of the staff
    // starts to talk
    onModeChanged: {
        if (still || !ready) return
        if (mode === "speaking") { act("regard"); beat.interval = 1300; beat.restart() }
        else if (mode === "listening") { act("startle"); beat.interval = 1800; beat.restart() }
    }

    // The body is slow, the head is quick: between them she bends. Each hangs on a spring of
    // its own, stepped with the frames (a SpringAnimation stands still for as long as its goal
    // moves in every frame, which is what a pointer does)
    property real bodyX: 0
    property real headX: 0
    property real bodyY: 1
    property real headY: 1
    /// How fast body and head move, across and down
    property var speed: [0, 0, 0, 0]
    FrameAnimation {
        running: g.visible && g.ready && !g.still
        onTriggered: {
            let bx = g.bodyX, hx = g.headX, by = g.bodyY, hy = g.headY
            const v = g.speed
            let left = Math.min(0.06, frameTime)
            while (left > 0) {
                const dt = Math.min(left, 0.008)
                left -= dt
                v[0] += (42 * (g.aimX - bx) - 10.4 * v[0]) * dt; bx += v[0] * dt
                v[1] += (170 * (g.aimX - hx) - 18 * v[1]) * dt; hx += v[1] * dt
                v[2] += (42 * (g.aimY - by) - 10.4 * v[2]) * dt; by += v[2] * dt
                v[3] += (170 * (g.aimY - hy) - 18 * v[3]) * dt; hy += v[3] * dt
            }
            g.bodyX = bx; g.headX = hx; g.bodyY = by; g.headY = hy
            // A turn of her body is a motor that starts: heard once, as large as the turn is fast
            const fast = Math.abs(v[0]) + Math.abs(v[2])
            if (fast > 0.5 && g.calm) { g.calm = false; g.sound(fast > 1.3 ? "arm-l" : "arm-m", fast / 2.2) }
            else if (fast < 0.12) g.calm = true

            const dt = Math.min(0.05, frameTime)
            g.clock += dt
            if (g.todo.length > 0) {
                const due = g.todo.filter(t => t.at <= g.clock)
                if (due.length > 0) {
                    g.todo = g.todo.filter(t => t.at > g.clock)
                    for (const t of due) t.run()
                }
            }
            // Her voice: as loud as it is said to be, else the flicker of someone talking
            let loud = 0
            if (g.mode === "speaking") {
                if (g.level >= 0) loud = g.level
                else { g.quiet -= dt; if (g.quiet <= 0) { g.quiet = g.rnd(0.09, 0.2); g.voiced = Math.random() < 0.22 ? 0.1 : g.rnd(0.35, 1) } loud = g.voiced }
            }
            g.loud += (loud - g.loud) * Math.min(1, dt * 18)
            let step = dt
            while (step > 0) {
                const h = Math.min(step, 0.006)
                step -= h
                for (const p of g.parts) {
                    const k = g.springs[p]
                    g.rate[p] += (k[0] * (g.goal[p] - g[p]) - k[1] * g.rate[p]) * h
                    g[p] += g.rate[p] * h
                }
            }
            g.pose()
        }
    }
    property bool calm: true
    /// 1 drawn up, 0 down. Hydraulics let her down and pull her up: as long as they are heard
    /// (the sounds lower and raise). Down she travels evenly and meets the stop at the end,
    /// a little past it and back, when the sound has its stop (ApStyle.lowering); up she starts
    /// slowly and is pulled away
    property real drawn: down ? 0 : 1
    Behavior on drawn {
        // Where she is before her figure is there is not seen: she starts from it at once
        enabled: g.ready
        NumberAnimation {
            duration: g.down ? 900 : 820
            easing.type: g.down ? Easing.BezierSpline : Easing.InCubic
            easing.bezierCurve: ApStyle.lowering
        }
    }
    property real sway: 0
    SequentialAnimation on sway {
        running: g.visible && g.ready
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: g.mode === "thinking" ? 900 : 3400; easing.type: Easing.InOutSine }
        NumberAnimation { to: -1; duration: g.mode === "thinking" ? 900 : 3400; easing.type: Easing.InOutSine }
    }
    property real nodBy: 0
    SequentialAnimation {
        id: nodding
        NumberAnimation { target: g; property: "nodBy"; to: 1; duration: 130; easing.type: Easing.OutQuad }
        NumberAnimation { target: g; property: "nodBy"; to: 0; duration: 420; easing.type: Easing.OutBack }
    }
    property real askew: mode === "thinking" ? 1 : 0
    Behavior on askew { NumberAnimation { duration: 500; easing.type: Easing.InOutQuad } }

    readonly property var joints: ["rotates", "string1", "string2", "string3", "string4", "string5", "centerX", "centerZ", "shoulder", "neckZ", "neckY", "head",
        "bolt", "chainbolt", "ear", "headInner", "headOuter", "eyeTurn", "flapTop", "flapBottom"]
    property var rest: ({})
    /// More turns on top of what she does by herself: { joint: [x, y, z] } in degrees
    property var extra: ({})
    onExtraChanged: pose()
    function pose() {
        if (!ready || !rest.rotates) return
        const upB = 1 - Math.max(0, Math.min(1, bodyY)), upH = 1 - Math.max(0, Math.min(1, headY))
        // As far up as takes her out of sight and no further: the way is seen from end to end
        loader.item.rig.position = Qt.vector3d(0, drawn * 5, 0)
        const by = {}
        const turn = (name, x, y, z) => { const t = by[name] || (by[name] = [0, 0, 0]); t[0] += x; t[1] += y; t[2] += z }
        turn("rotates", 0, 34 * bodyX, 0)
        turn("string1", 0, 0, 7 * (bodyX - headX) + 1.2 * sway)
        turn("string3", 0, 5 * upB + 0.8 * sway, 0)
        turn("centerX", 20 * upB, 0, 9 * askew)
        turn("shoulder", 26 * upH - 10 * nodBy, 0, 0)
        turn("neckZ", 14 * (headX - bodyX), 0, 0)
        turn("neckY", 0, 12 * upH - 12 * nodBy, 0)
        turn("head", 0, 0, 10 * askew + 1.5 * sway + 14 * tilt)
        // Her own moves: the face to who sits there, the eye, its two flaps, the disc that
        // carries the eye, the shell around it, and the links of her body. Each part of her head
        // turns about its true hinge and stops where it would touch another part (the stops were
        // measured on the model; the workbench LabGView of the rig in ApertureAssets shows them);
        // a spring that overshoots meets the stop, as a motor does.
        // The arms hold the body and bend with it (reach()); the further it turns, the more they
        // have to bend, so it turns no more than twelve degrees
        turn("centerZ", 0, 0, 12 * Math.max(face, facing))
        // The eye turns in the disc: up and down freely, to the sides until it meets the edge of
        // the slot in the shell
        turn("eyeTurn", stop(7 + 23 * eyeUp - 3 * loud, 0, 30), 0, stop(11 * eyeSide, -8.5, 9.5))
        // The flaps are two shells around the eye that touch each other at rest: shut, the top
        // one comes down three degrees and the bottom one up one and a half, until their edges
        // meet; open, the top one goes back nine degrees and the bottom one two, until the
        // housing stops them
        const shutTop = lidTop >= 0 ? 3 * Math.min(1, lidTop) : 9 * Math.max(-1, lidTop)
        const shutBottom = lidBottom >= 0 ? 1.5 * Math.min(1, lidBottom) : 2 * Math.max(-1, lidBottom)
        turn("flapTop", stop(shutTop - 1.5 * loud, -10, 3), 0, 0)
        turn("flapBottom", -stop(shutBottom - 0.6 * loud, -2.2, 1.5), 0, 0)
        // The shell sits tight on her head and only gives a degree; the disc turns in the shell
        // until the eye meets the edge of the slot in it
        const outer = stop(shell, -0.7, 1)
        turn("headOuter", outer, 0, 0)
        turn("headInner", outer + stop(4 * inner - 1.5 * loud, -2.4, 3.4), 0, 0)
        turn("string4", 9 * twist, 0, 0)
        turn("string5", 0, 6.5 * lean, 0)
        turn("string2", 0, 3.6 * rear, 0)
        for (const name in extra) turn(name, extra[name][0], extra[name][1], extra[name][2])
        for (const name of joints) {
            const t = by[name]
            if (!t || !loader.item[name]) continue
            const q = rest[name].times(Quaternion.fromEulerAngles(t[0], t[1], t[2]))
            loader.item[name].rotation = q
            // The two flaps are shells around her eye: they turn about its centre, where the
            // joint of the eye is. Their own joints sit forty units behind it, in the middle of
            // her head, and about those they would swing through the eye and through each other
            if (name === "flapTop" || name === "flapBottom") loader.item[name].position = q.times(rest[name].inverted()).times(restAt[name])
        }
        reach()
    }
    /// Where the flaps sit in the frame of the eye, at rest
    property var restAt: ({})

    // Her two arms hang from the top of her body and hold it at its middle. In the model each is
    // a chain of links that a solver keeps on its holder; Qt Quick 3D solves nothing, so without
    // this the arms would stay where they hang while the body turns into them. Each pose the
    // links start from their rest and, from the top down, each turns a share of what brings the
    // hand to where the body holds it now, over and over: so the whole arm bends a little rather
    // than its last link a lot. The hand keeps the hold it has at rest
    property var arms: []
    function find(node, name) {
        if (node.objectName === name) return node
        for (const c of node.children) { const f = find(c, name); if (f) return f }
        return null
    }
    function holdArms(item) {
        const chains = [["arm02_01", "arm02_02", "arm02_03", "arm02_04", "arm02_05", "arm02_06", "arm02_ik"],
            ["arm_01_01", "arm_01_03", "arm_01_05", "arm_01_07", "arm_01_09", "arm_01_11", "arm_01_ik"]]
        const copy = q => Qt.quaternion(q.scalar, q.x, q.y, q.z)
        const body = item.centerZ
        const out = []
        for (const names of chains) {
            const nodes = names.map(n => find(item, n))
            if (!body || nodes.some(n => !n)) continue
            const hand = nodes[5], holder = nodes[6]
            out.push({
                links: nodes.slice(0, 5), hand: hand, body: body,
                rest: nodes.slice(0, 6).map(n => copy(n.rotation)),
                // where the holder is in the hand and in the body, and how the hand sits in the body
                grip: hand.mapPositionFromScene(holder.scenePosition),
                goal: body.mapPositionFromScene(holder.scenePosition),
                hold: copy(body.sceneRotation.inverted().times(hand.sceneRotation))
            })
        }
        g.arms = out
    }
    function reach() {
        for (const arm of arms) {
            for (let i = 0; i < 6; i++) (i < 5 ? arm.links[i] : arm.hand).rotation = arm.rest[i]
            const goal = arm.body.mapPositionToScene(arm.goal)
            for (let pass = 0; pass < 10; pass++) {
                arm.hand.rotation = arm.hand.parent.sceneRotation.inverted().times(arm.body.sceneRotation).times(arm.hold)
                if (arm.hand.mapPositionToScene(arm.grip).minus(goal).length() < 1e-4) break
                for (let i = 0; i < 5; i++) {
                    const link = arm.links[i], up = link.parent
                    const at = link.position
                    const e = up.mapPositionFromScene(arm.hand.mapPositionToScene(arm.grip)).minus(at)
                    const t = up.mapPositionFromScene(goal).minus(at)
                    const axis = e.crossProduct(t)
                    const s = axis.length()
                    if (s < 1e-9) continue
                    const deg = 0.45 * Math.atan2(s, e.dotProduct(t)) * 180 / Math.PI
                    link.rotation = Quaternion.fromAxisAndAngle(axis.times(1 / s), deg).times(link.rotation)
                }
            }
        }
    }

    /// More room to the right of her item and under it, in pixels. She is drawn there too, at
    /// the same place and size as without it: what she turns or leans over, she covers
    property real roomRight: 0
    property real roomBottom: 0

    View3D {
        width: g.width + g.roomRight
        height: g.height + g.roomBottom
        // Only a picture: the pointer goes through it to whatever she hangs before
        containmentMask: QtObject { function contains(point: point): bool { return false } }
        environment: SceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
        }
        // An eye that opens 36 degrees over the height of her item, and of what it sees more to
        // the right and below: the same picture, cut wider
        FrustumCamera {
            readonly property real step: 2 * clipNear * Math.tan(18 * Math.PI / 180) / Math.max(1, g.height)
            position: Qt.vector3d(0, -6.3, 11.6)
            eulerRotation.x: 2
            clipNear: 0.1
            clipFar: 200
            top: step * g.height / 2
            bottom: -step * (g.height / 2 + g.roomBottom)
            left: -step * g.width / 2
            right: step * (g.width / 2 + g.roomRight)
        }
        DirectionalLight { eulerRotation: Qt.vector3d(-35, -25, 0); brightness: 1.7 }
        DirectionalLight { eulerRotation: Qt.vector3d(25, 150, 0); brightness: 0.5 }
        Loader3D {
            asynchronous: true
            id: loader
            source: g.model
            active: g.model.toString() !== ""
            onLoaded: {
                item.rig.rotation = Quaternion.fromEulerAngles(0, 180, 0)
                item.rig.scale = Qt.vector3d(0.02, 0.02, 0.02)
                const r = {}
                // A copy: what a joint gives is a view on its rotation, which would follow it
                for (const j of g.joints) { if (!item[j]) continue; const q = item[j].rotation; r[j] = Qt.quaternion(q.scalar, q.x, q.y, q.z) }
                const at = {}
                for (const j of ["flapTop", "flapBottom"]) { if (!item[j]) continue; const p = item[j].position; at[j] = Qt.vector3d(p.x, p.y, p.z) }
                g.restAt = at
                g.holdArms(item)
                g.rest = r
                g.pose()
            }
        }
    }
}
