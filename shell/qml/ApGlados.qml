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
    Behavior on facing { NumberAnimation { duration: ApStyle.ms(700); easing.type: Easing.InOutQuad } }
    /// She is down in the room; else drawn up out of sight
    property bool down: true
    /// idle, thinking, speaking or listening
    property string mode: "idle"
    /// How loud her voice is right now, 0 to 1, where that is known
    property real level: -1
    /// Nothing moves by itself: for a picture of one pose (call a move, then `settle`)
    property bool still: ApStyle.calm
    onStillChanged: if (g.still) g.hold()
    readonly property bool ready: loader.status === Loader3D.Ready
    /// arm-s, arm-m, arm-l or shutter; size 0 to 1
    signal moved(string kind, real size)
    function nod() { nodding.restart(); sound("arm-s", 0.4) }

    // ---------------------------------------------------------------- how she hangs
    // What of her moves by itself, each on a spring: 0 is how she hangs
    readonly property var parts: ["face", "eyeUp", "eyeSide", "lidTop", "lidBottom", "inner", "shell", "twist", "lean", "rear", "tilt"]
    /// How stiff the spring of each part is, and how much it is damped: she is heavy, her eye is not
    readonly property var springs: ({
        face: [30, 8.6], eyeUp: [210, 23], eyeSide: [210, 23], lidTop: [460, 36], lidBottom: [460, 36], inner: [95, 14],
        shell: [58, 11], twist: [24, 7.6], lean: [30, 8.6], rear: [22, 7.4], tilt: [44, 10]
    })
    readonly property var goal: ({ face: 0, eyeUp: 0, eyeSide: 0, lidTop: 0, lidBottom: 0, inner: 0, shell: 0, twist: 0, lean: 0, rear: 0, tilt: 0 })
    readonly property var rate: ({ face: 0, eyeUp: 0, eyeSide: 0, lidTop: 0, lidBottom: 0, inner: 0, shell: 0, twist: 0, lean: 0, rear: 0, tilt: 0 })
    /// Where each part is, with all else that turns a joint (ApGladosJoints.pose): body and head
    /// on their way to where she looks, the sway (and `swing`, how far she is in it: one for each
    /// way across), the nod, how loud she is. Plain numbers in one
    /// object, not properties: they change with every frame, and nothing is bound to them
    readonly property var now: ({
        face: 0, eyeUp: 0, eyeSide: 0, lidTop: 0, lidBottom: 0, inner: 0, shell: 0, twist: 0, lean: 0, rear: 0, tilt: 0,
        bodyX: 0, headX: 0, bodyY: 1, headY: 1, facing: 0, swing: 0, sway: 0, askew: 0, nod: 0, loud: 0
    })
    /// The parts that are not at rest
    readonly property var awake: []
    /// How she holds her eye when she does nothing: narrowed while she listens to the staff
    readonly property real lids: mode === "listening" ? 0.42 : mode === "thinking" ? 0.2 : 0
    onLidsChanged: { to("lidTop", lids); to("lidBottom", lids) }
    function to(part, value) {
        g.goal[part] = value
        if (g.awake.indexOf(part) < 0) g.awake.push(part)
    }
    function rnd(a, b) { return a + Math.random() * (b - a) }
    /// A motor ran: whether it is heard is for who shows the figure to say (ApMotors)
    function sound(kind, size) {
        if (g.still || !g.down || g.drawn > 0.02 || !g.visible) return
        g.moved(kind, Math.max(0, Math.min(1, size)))
    }
    /// Where she is, at once: for a picture
    function settle() {
        for (const p of g.parts) { g.now[p] = g.goal[p]; g.rate[p] = 0 }
        g.awake.length = 0
        g.now.bodyX = g.now.headX = g.aimX; g.now.bodyY = g.now.headY = g.aimY
        g.now.loud = g.loud; g.now.sway = g.sway
        g.pose()
    }
    /// How loud she is and how far she sways, for a picture (`settle`)
    property real loud: 0
    property real sway: 0
    /// More turns on top of what she does by herself: { joint: [x, y, z] } in degrees
    property var extra: ({})
    onExtraChanged: pose()
    /// All of her joints to where she hangs now
    function pose() {
        if (!ready) return
        g.now.askew = g.askew; g.now.facing = g.facing; g.now.nod = g.nodBy
        joints.pose(g.now, g.extra, true)
        g.place(g.drawn)
        g.mark()
    }
    ApGladosJoints { id: joints }

    // What she does by herself, and when
    ApGladosMoves { id: life; her: g }
    function act(name) { life.act(name) }
    function blink() { life.blink() }

    // ---------------------------------------------------------------- every frame
    /// She is drawn up out of sight: nothing of her runs and nothing is drawn
    readonly property bool gone: !down && drawn >= 1
    /// Someone can see her: she is there, and not in a window that is hidden (the shell runs all
    /// day, and Aperture only now and then)
    readonly property bool seen: visible && ready && !gone && Window.visibility !== Window.Hidden
    // The body is slow, the head is quick: between them she bends. Each hangs on a spring of
    // its own, stepped with the frames (a SpringAnimation stands still for as long as its goal
    // moves in every frame, which is what a pointer does)
    /// How fast body and head move, across and down
    readonly property var speed: [0, 0, 0, 0]
    property bool calm: true
    FrameAnimation {
        running: g.seen && !g.still
        onTriggered: g.tick(frameTime)
    }
    /// How much of her is drawn. The first drawing is the dear one, a sixth of a second in one
    /// piece: her pictures are read and go to the graphics card, her materials are made there. So
    /// one picture more comes with every frame, on specks of nothing (they stay until she has them:
    /// what a frame does not use is thrown away), and then she herself, first with her lamps
    /// painted as the rest of her and then with what they are made of: each kind of material is
    /// compiled when it is first drawn. Until `whole` she is drawn, but not seen
    property int frames: 0
    readonly property int stage: still ? maps.length + 3 : frames
    readonly property bool whole: stage > maps.length + 2
    onStageChanged: if (stage === maps.length + 2) wear()
    /// What has more than one material of her, and which
    property var body: null
    property var coat: []
    function dress(node) {
        if (node.materials !== undefined && node.materials.length > 1) { g.body = node; g.coat = Array.from(node.materials) }
        for (const c of node.children) g.dress(c)
    }
    function wear() { if (g.body) g.body.materials = g.stage > g.maps.length + 1 ? g.coat : g.coat.map(m => m.emissiveMap ? g.coat[0] : m) }
    /// The pictures of her materials
    property var maps: []
    function seek(node, found) {
        if (node.materials !== undefined) for (const m of node.materials) for (const k of ["baseColorMap", "emissiveMap", "normalMap", "roughnessMap", "metalnessMap", "opacityMap", "occlusionMap"])
            if (m[k] && found.indexOf(m[k]) < 0) found.push(m[k])
        for (const c of node.children) g.seek(c, found)
        return found
    }
    function tick(took) {
        if (!g.whole) g.frames++
        const now = g.now
        const dt = took < 0.05 ? took : 0.05
        g.follow(now, took < 0.06 ? took : 0.06)
        life.pass(dt)
        // Her voice follows within a few hundredths of a second
        const loud = g.mode === "speaking" ? life.voice(dt, g.level) : 0
        now.loud += (loud - now.loud) * Math.min(1, dt * 18)
        if (now.loud < 0.0005 && loud === 0) now.loud = 0
        g.spring(now, dt)
        now.swing = (now.swing + dt / (g.mode === "thinking" ? 0.9 : 3.4)) % 2
        now.sway = Math.sin(now.swing * Math.PI)
        now.askew = g.askew; now.facing = g.facing; now.nod = g.nodBy
        const went = g.travel(dt)
        if (joints.pose(now, g.extra, false) || went) g.mark()
    }
    /// Body and head on their way to where she looks
    function follow(now, left) {
        const v = g.speed, x = g.aimX, y = g.aimY
        let bx = now.bodyX, hx = now.headX, by = now.bodyY, hy = now.headY
        let v0 = v[0], v1 = v[1], v2 = v[2], v3 = v[3]
        // There, and at rest
        if (Math.abs(x - bx) + Math.abs(x - hx) + Math.abs(y - by) + Math.abs(y - hy) + Math.abs(v0) + Math.abs(v1) + Math.abs(v2) + Math.abs(v3) < 0.0004) { g.calm = true; return }
        while (left > 0) {
            const dt = left < 0.008 ? left : 0.008
            left -= dt
            v0 += (42 * (x - bx) - 10.4 * v0) * dt; bx += v0 * dt
            v1 += (170 * (x - hx) - 18 * v1) * dt; hx += v1 * dt
            v2 += (42 * (y - by) - 10.4 * v2) * dt; by += v2 * dt
            v3 += (170 * (y - hy) - 18 * v3) * dt; hy += v3 * dt
        }
        now.bodyX = bx; now.headX = hx; now.bodyY = by; now.headY = hy
        v[0] = v0; v[1] = v1; v[2] = v2; v[3] = v3
        // A turn of her body is a motor that starts: heard once, as large as the turn is fast
        const fast = Math.abs(v0) + Math.abs(v2)
        if (fast > 0.5 && g.calm) { g.calm = false; g.sound(fast > 1.3 ? "arm-l" : "arm-m", fast / 2.2) }
        else if (fast < 0.12) g.calm = true
    }
    /// The parts that are awake, a frame further on their springs; one that has arrived sleeps
    function spring(now, dt) {
        for (let i = g.awake.length - 1; i >= 0; i--) {
            const p = g.awake[i], k = g.springs[p], stiff = k[0], damp = k[1], goal = g.goal[p]
            let at = now[p], v = g.rate[p], left = dt
            while (left > 0) {
                const h = left < 0.006 ? left : 0.006
                left -= h
                v += (stiff * (goal - at) - damp * v) * h
                at += v * h
            }
            if (Math.abs(goal - at) < 0.0002 && Math.abs(v) < 0.001) { at = goal; v = 0; g.awake.splice(i, 1) }
            now[p] = at; g.rate[p] = v
        }
    }

    // ---------------------------------------------------------------- down and up
    /// 1 drawn up, 0 down. Hydraulics let her down and pull her up: as long as they are heard
    /// (the sounds lower and raise). Down she travels evenly and meets the stop at the end,
    /// a little past it and back, when the sound has its stop (ApStyle.lowering); up she starts
    /// slowly and is pulled away, within `riseTime`
    property real drawn: 1
    property int riseTime: 400
    onDownChanged: leave()
    // Before her figure is there nothing of her way is seen: she hangs where she belongs once it
    // is (unless being there is what lets her down: then she is on her way already)
    onReadyChanged: if (ready && g.still) hold(); else if (ready && !way.running) stand()
    /// She hangs where she belongs and looks where she would look, and stays so (`still`)
    function hold() { g.settle(); g.stand() }
    function stand() {
        way.stop()
        g.drawn = g.down ? 0 : 1
        g.push = 0; g.pace = 0
        g.place(g.drawn)
        g.mark()
    }
    function leave() {
        if (g.still) { g.hold(); return }
        if (!g.ready) { g.stand(); return }
        way.stop()
        // All the way up she stood still: she was not moved any more once she was out of sight
        if (g.drawn >= 1) { g.pace = 0; g.place(1) }
        // Turned round halfway she first goes on a little the way she went, and then comes back
        g.push = Math.max(-4, Math.min(4, g.pace))
        g.pushed = 0
        // From hanging, as far up as takes the lowest of her out of sight just now
        if (!g.down && g.at < 0.02) g.reach = Math.max(5, Math.min(6.5, g.over() + 0.25))
        way.from = g.drawn
        way.to = g.down ? 0 : 1
        way.duration = g.down ? 900 : g.riseTime
        way.easing.type = g.down ? Easing.BezierSpline : Easing.InCubic
        way.start()
    }
    NumberAnimation { id: way; target: g; property: "drawn"; easing.bezierCurve: ApStyle.lowering }
    /// How much further up the lower end of her head is out of the picture
    function over() {
        const p = joints.chin()
        if (p === null) return 0
        const z = eye.z - p[2]
        return z * (eye.cosine * eye.half + eye.sine) / (eye.cosine - eye.sine * eye.half) - (p[1] - eye.y)
    }
    /// How far up is out of sight, in units of her scene
    property real reach: 5
    /// Where on her way she was put last, how fast she went there, and what is left of that after
    /// she was turned round, `pushed` seconds ago
    property real at: 1
    property real pace: 0
    property real push: 0
    property real pushed: 0
    /// A frame further on her way; says whether she moved
    function travel(dt) {
        let at = g.drawn
        if (g.push !== 0) {
            g.pushed += dt
            const left = 1 - g.pushed / 0.3
            if (left > 0) at += g.push * g.pushed * left * left
            else g.push = 0
        }
        if (at === g.at) { if (g.pace !== 0) g.pace = 0; return false }
        if (dt > 0) g.pace = (at - g.at) / dt
        g.place(at)
        return true
    }
    /// The figure to where it is on its way
    function place(at) {
        g.at = at
        if (loader.item) loader.item.rig.position = Qt.vector3d(0, at * g.reach, 0)
    }

    /// The lower end of her head, in the coordinates of her item: for a leader that ends at her.
    /// It follows her, in steps of half a pixel
    readonly property point chin: lowest
    property point lowest: Qt.point(width / 2, height * 0.75)
    function mark() {
        const p = joints.chin()
        if (p === null) return
        // As the camera below sees it
        const depth = (eye.z - p[2]) * eye.cosine - (p[1] - eye.y) * eye.sine
        const k = g.height / 2 / (depth * eye.half)
        const x = g.width / 2 + p[0] * k, y = g.height / 2 - ((p[1] - eye.y) * eye.cosine + (p[2] - eye.z) * eye.sine) * k
        if (Math.abs(x - g.lowest.x) > 0.5 || Math.abs(y - g.lowest.y) > 0.5) g.lowest = Qt.point(x, y)
    }
    property real nodBy: 0
    SequentialAnimation {
        id: nodding
        NumberAnimation { target: g; property: "nodBy"; to: 1; duration: ApStyle.ms(130); easing.type: Easing.OutQuad }
        NumberAnimation { target: g; property: "nodBy"; to: 0; duration: ApStyle.ms(420); easing.type: Easing.OutBack }
    }
    property real askew: mode === "thinking" ? 1 : 0
    Behavior on askew { NumberAnimation { duration: ApStyle.ms(500); easing.type: Easing.InOutQuad } }

    /// More room to both sides of her item and under it, in pixels. She is drawn there too, at
    /// the same place and size as without it: what she turns or leans over, she covers
    property real roomLeft: 0
    property real roomRight: 0
    property real roomBottom: 0

    View3D {
        id: view
        // As much of that room as she can ever reach into and no more, or every frame would draw
        // and copy a picture the most of which is empty: over all her poses she stays within 0.51
        // of her height to either side of the middle, and above 0.85 of it (measured on her mesh;
        // whole for a workbench that moves the camera)
        readonly property real before: Math.ceil(g.still ? g.roomLeft : Math.max(0, Math.min(g.roomLeft, 0.58 * g.height - g.width / 2)))
        x: -before
        width: before + (g.still ? g.width + g.roomRight : Math.ceil(Math.min(g.width + g.roomRight, g.width / 2 + 0.58 * g.height)))
        height: g.still ? g.height + g.roomBottom : Math.ceil(Math.min(g.height + g.roomBottom, 0.92 * g.height))
        visible: !g.gone
        opacity: g.whole ? 1 : 0.002
        // Only a picture: the pointer goes through it to whatever she hangs before
        containmentMask: QtObject { function contains(point: point): bool { return false } }
        camera: eye
        environment: SceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
        }
        // An eye that opens 36 degrees over the height of her item, and of what it sees more to
        // the sides and below: the same picture, cut wider
        FrustumCamera {
            id: eye
            readonly property real half: Math.tan(18 * Math.PI / 180)
            readonly property real step: 2 * clipNear * half / Math.max(1, g.height)
            readonly property real cosine: Math.cos(2 * Math.PI / 180)
            readonly property real sine: Math.sin(2 * Math.PI / 180)
            position: Qt.vector3d(0, -6.3, 11.6)
            eulerRotation.x: 2
            clipNear: 0.1
            clipFar: 200
            top: step * g.height / 2
            bottom: -step * (view.height - g.height / 2)
            left: -step * (g.width / 2 + view.before)
            right: step * (view.width - view.before - g.width / 2)
        }
        DirectionalLight { eulerRotation: Qt.vector3d(-35, -25, 0); brightness: 1.7 }
        DirectionalLight { eulerRotation: Qt.vector3d(25, 150, 0); brightness: 0.5 }
        Repeater3D {
            model: g.whole ? 0 : g.maps.length
            Model {
                required property int index
                visible: g.stage > index
                source: "#Rectangle"
                position: Qt.vector3d(0, -6, 0)
                scale: Qt.vector3d(0.0001, 0.0001, 0.0001)
                materials: DefaultMaterial { lighting: DefaultMaterial.NoLighting; diffuseMap: g.maps[index] }
            }
        }
        Loader3D {
            asynchronous: true
            id: loader
            visible: g.stage > g.maps.length
            source: g.model
            active: g.model.toString() !== ""
            onLoaded: {
                item.rig.rotation = Quaternion.fromEulerAngles(0, 180, 0)
                item.rig.scale = Qt.vector3d(0.02, 0.02, 0.02)
                joints.hold(item)
                g.maps = g.seek(item, [])
                g.dress(item)
                g.wear()
                g.pose()
            }
        }
    }
}
