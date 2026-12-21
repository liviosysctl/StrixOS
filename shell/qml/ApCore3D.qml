// A core of the staff in three dimensions: the model import.sh of ApertureAssets made, with its
// lids, its handles and its eye as parts of their own, hanging in the hanger StrixOS brings
// (mount/Mount.qml, drawn by shell/figures/mount.py): a rod from the rail above, a swivel, and
// a jointed arm down to a ball in the socket at the back of the core, so the core is free all
// round as seen from the front. So it can do what a core does: come down and go up on the rod,
// bob on it, turn on its own axis, lean to the side, nod, blink with both lids, slant a lid,
// wave its handles and look around with its eye. The eye is the model's own
// glass dome, deep in the face behind the lids, lit from within by ApEye; the housing it sits in
// glows in its colour (eye/well.frag).
//
// `who` says which of the staff it is: that sets its eye (ApEye) and how it carries itself
// (ApCast), idle and while it speaks. `down` is how far it has come down: 0 above the picture,
// 1 hanging. `level` is how loud its voice is right now, 0 to 1, where that is known. `lookX`,
// `lookY` say where the pointer is from here (-1 to 1, to the right and down) once `watching`
// is set; with `front` it looks out of the screen at who sits there instead. As a `portrait`
// it has no hanger and fills the picture: the face of who has written. `roomLeft`, `roomRight`
// and `roomBottom` let its picture reach beyond its item.
// Whenever a motor runs, `moved` says which kind of move it was and how large (ApMotors decides
// what of that is heard).
//   ApCore3D { model: "file:///…/Core.qml"; who: "space"; down: 1; speaking: true }
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

Item {
    id: core

    property url model
    property string who: ""
    property color tint: ApStyle.eye(who)
    property real down: 1
    property bool speaking: false
    property real level: -1
    property bool portrait: false
    /// How much higher than the middle of the picture it hangs, in the units of the model
    property real lift: 0
    property real lookX: 0
    property real lookY: 0
    property bool watching: false
    /// It looks straight out of the screen at who sits there and keeps to that: its moves of
    /// character go on and come back to it, and it does not follow the pointer (the desktop)
    property bool front: false
    /// More room to the left of its item, to the right and under it, in pixels. It is drawn
    /// there too, at the same place and size as without it: where it swings or turns beyond
    /// its item it is not cut off. The pointer goes through the picture
    property real roomLeft: 0
    property real roomRight: 0
    property real roomBottom: 0
    /// Nothing moves by itself: for a picture of one pose (set the parts, then call `settle`)
    property bool still: false
    readonly property bool ready: figure.status === Loader3D.Ready && (core.portrait || hanger.status === Loader3D.Ready)
    readonly property var me: ApCast.of(who)
    /// The picture of the housing of the eye, for the light of its well
    property Texture wellMap: null
    /// blink, servo-s, servo-m, servo-l, nod, shimmy, twitch or spin; size 0 to 1
    signal moved(string kind, real size)

    // ---------------------------------------------------------------- what moves
    // Where each part is; `goal` is where it wants to be, and it gets there on a spring
    property real yaw: 0
    property real pitch: 0
    property real roll: 0
    property real heave: 0
    property real thrust: 0
    property real lidTop: 0
    property real lidBottom: 0
    property real brow: 0
    /// How slanted the upper lid is: as much as the brow says, less as the lids close, so that
    /// shut lids meet all along and nothing of the eye shows between them
    readonly property real slant: brow * Math.max(0, Math.min(1, (1 - lidTop) / 0.35))
    property real handleTop: 0
    property real handleBottom: 0
    property real eyeX: 0
    property real eyeY: 0
    property real pupil: 1
    /// How bright the eye is, and what turns in it
    property real lit: 1
    property real spin: 0
    /// The shaking of one that trembles
    property real shakeX: 0
    property real shakeZ: 0

    readonly property var parts: ["yaw", "pitch", "roll", "heave", "thrust", "lidTop", "lidBottom", "brow", "handleTop", "handleBottom", "eyeX", "eyeY", "pupil"]
    /// How stiff the spring of each part is; how much it is damped is the cast's (`damp`)
    readonly property var springs: ({
        yaw: 46, pitch: 78, roll: 64, heave: 70, thrust: 90, lidTop: 520, lidBottom: 520,
        brow: 130, handleTop: 150, handleBottom: 150, eyeX: 330, eyeY: 330, pupil: 170
    })
    property var goal: ({ yaw: 0, pitch: 0, roll: 0, heave: 0, thrust: 0, lidTop: 0, lidBottom: 0, brow: 0, handleTop: 0, handleBottom: 0, eyeX: 0, eyeY: 0, pupil: 1 })
    property var speed: ({ yaw: 0, pitch: 0, roll: 0, heave: 0, thrust: 0, lidTop: 0, lidBottom: 0, brow: 0, handleTop: 0, handleBottom: 0, eyeX: 0, eyeY: 0, pupil: 1 })
    /// Where it faces when nothing else turns it: a look around changes that
    property real faceYaw: 0
    property real facePitch: 0
    /// What is still to come of a move: [{ at, run }], in seconds of `clock`
    property var todo: []
    property real clock: 0
    property real voiced: 0
    property real quiet: 0
    /// How loud the voice is, followed quickly (for the light of the eye) and slowly (for what
    /// moves: a sentence lifts the handles and the head, a syllable does not shake them)
    property real voice: 0
    property real sway: 0

    function to(part, value) { core.goal[part] = value }
    function later(ms, run) { core.todo.push({ at: core.clock + ms / 1000, run: run }) }
    function rnd(a, b) { return a + Math.random() * (b - a) }
    function side() { return Math.random() < 0.5 ? -1 : 1 }
    /// A motor ran: whether it is heard is for who shows the figure to say (ApMotors)
    function sound(kind, size) {
        if (core.still || core.down < 0.98 || !core.visible) return
        core.moved(kind, Math.max(0, Math.min(1, size)))
    }

    /// As it holds itself when it does nothing
    function rest() {
        to("lidTop", me.lids); to("lidBottom", me.lids * 0.85); to("brow", me.brow)
        to("handleTop", me.handles); to("handleBottom", me.handles)
        to("pupil", 1); to("roll", 0); to("heave", 0); to("thrust", 0)
        to("yaw", core.faceYaw); to("pitch", core.facePitch)
    }
    /// Where it is, at once: for a picture
    function settle() {
        for (const p of core.parts) { core[p] = core.goal[p]; core.speed[p] = 0 }
    }
    function blink() {
        to("lidTop", 1); to("lidBottom", 1)
        later(120, () => { to("lidTop", core.me.lids); to("lidBottom", core.me.lids * 0.85) })
        sound("blink", 0.4)
    }
    /// Turns to where the pointer is
    function face(much) {
        core.faceYaw = Math.max(-1, Math.min(1, core.lookX)) * 34 * much
        core.facePitch = -Math.max(-1, Math.min(1, core.lookY)) * 20 * much
        to("yaw", core.faceYaw); to("pitch", core.facePitch)
        to("eyeX", Math.max(-1, Math.min(1, core.lookX * 1.4))); to("eyeY", -Math.max(-1, Math.min(1, core.lookY * 1.4)))
    }
    /// Whether it turns to the pointer: not while it looks out of the screen
    readonly property bool follows: watching && !front
    /// Facing out of the screen again, after a move that turned it away (`front`); a whole
    /// turn on its axis is not wound back
    function home() {
        core.faceYaw = Math.round(core.faceYaw / 360) * 360; core.facePitch = 0
        to("yaw", core.faceYaw); to("pitch", 0); to("eyeX", 0); to("eyeY", 0)
    }
    /// Which move turned it away last: only that one brings it back
    property int turns: 0
    onFrontChanged: if (front) home()

    /// One move of the cast (ApCast). `r` is how far this one goes. Every move goes somewhere,
    /// holds and comes back: no move turns back sooner than about a quarter of a second, so
    /// that nothing vibrates; only `dart` and `shimmy`, which are Anxiety's, are quicker
    function act(name) {
        const r = me.reach
        if (name === "glance") {
            if (core.follows && Math.random() < me.watch) face(1)
            // Looking out of the screen, only the eye wanders a little
            else if (core.front) { to("eyeX", rnd(-0.6, 0.6)); to("eyeY", rnd(-0.4, 0.4)) }
            else {
                core.faceYaw = rnd(-24, 24) * r; core.facePitch = rnd(-7, 9) * r
                to("yaw", core.faceYaw); to("pitch", core.facePitch); to("eyeX", rnd(-1, 1)); to("eyeY", rnd(-0.7, 0.7))
            }
            to("pupil", rnd(0.8, 1.2))
            sound("servo-s", 0.35)
        } else if (name === "tilt") {
            to("roll", side() * rnd(8, 15) * r)
            later(rnd(800, 1600), () => to("roll", 0))
            sound("servo-s", 0.4)
        } else if (name === "nod") {
            to("pitch", core.facePitch - 14 * r)
            later(300, () => to("pitch", core.facePitch))
            sound("nod", 0.5)
        } else if (name === "bow") {
            to("pitch", core.facePitch - 19 * r); to("lidTop", me.lids + 0.3)
            later(1000, () => { to("pitch", core.facePitch); to("lidTop", core.me.lids) })
            sound("servo-m", 0.5)
        } else if (name === "shake") {
            // No: once to each side, then back
            const s = side()
            to("yaw", core.faceYaw + s * 12 * r)
            later(340, () => to("yaw", core.faceYaw - s * 10 * r))
            later(700, () => to("yaw", core.faceYaw))
            sound("servo-m", 0.5)
        } else if (name === "flap") {
            const both = Math.random() < 0.5, up = rnd(14, 26) * r
            to("handleTop", me.handles + up); to("handleBottom", me.handles + (both ? up : -up * 0.6))
            later(rnd(380, 560), () => { to("handleTop", core.me.handles); to("handleBottom", core.me.handles) })
            sound("servo-s", 0.5)
        } else if (name === "fidget") {
            // Fiddles with its handles: one up, the other down, a little lean, then back
            const s = side()
            to("handleTop", me.handles + s * 12 * r); to("handleBottom", me.handles - s * 8 * r); to("roll", -s * 5 * r)
            later(rnd(450, 700), () => { to("handleTop", core.me.handles); to("handleBottom", core.me.handles); to("roll", 0) })
            sound("servo-s", 0.4)
        } else if (name === "shimmy") {
            // Anxiety's shiver: quick, small, many times
            const s = side()
            for (let i = 0; i < 6; i++) later(i * 85, () => { to("roll", i === 5 ? 0 : (i % 2 ? -1 : 1) * s * (8 - i) * r); to("handleTop", core.me.handles + (i % 2 ? 12 : -6)); to("handleBottom", core.me.handles + (i % 2 ? -6 : 12)) })
            later(540, () => { to("handleTop", core.me.handles); to("handleBottom", core.me.handles) })
            sound("shimmy", 0.7)
        } else if (name === "bounce") {
            // A hop on the rods: down, up, and back to where it hangs
            to("heave", -5.5 * r)
            later(280, () => to("heave", 4 * r))
            later(620, () => to("heave", 0))
            sound("servo-m", 0.6)
        } else if (name === "swing") {
            // Swings wide to one side and looks there, holds, and comes back
            const s = side()
            core.faceYaw = s * rnd(20, 32) * r
            to("yaw", core.faceYaw); to("roll", s * 12 * r); to("eyeX", s); to("handleTop", me.handles + 14); to("handleBottom", me.handles + 14)
            later(rnd(700, 1000), () => { to("roll", 0); to("handleTop", core.me.handles); to("handleBottom", core.me.handles) })
            sound("servo-l", 0.7)
        } else if (name === "spin") {
            core.faceYaw += side() * 360
            to("yaw", core.faceYaw); to("lidTop", -0.2); to("lidBottom", -0.2); to("handleTop", me.handles + 22); to("handleBottom", me.handles + 22)
            later(1100, () => core.rest())
            sound("spin", 0.9)
        } else if (name === "lookUp") {
            to("pitch", 26 * r); to("eyeY", 1); to("handleTop", me.handles + 20); to("pupil", 1.3)
            later(rnd(800, 1500), () => { to("pitch", core.facePitch); to("eyeY", 0); to("handleTop", core.me.handles); to("pupil", 1) })
            sound("servo-m", 0.6)
        } else if (name === "lean") {
            // The lunge: forward and down at once, held a moment, then back
            to("thrust", 18 * r); to("pitch", core.facePitch - 10 * r); to("heave", -3 * r)
            later(rnd(420, 600), () => { to("thrust", 0); to("pitch", core.facePitch); to("heave", 0) })
            sound("servo-l", 0.8)
        } else if (name === "glare") {
            if (core.follows) face(0.8)
            to("lidTop", 0.62); to("lidBottom", 0.5); to("brow", me.brow + 8); to("pupil", 0.7)
            later(rnd(900, 1400), () => core.rest())
            sound("servo-s", 0.4)
        } else if (name === "snort") {
            // Puffs up: the handles and the body go up together and settle
            to("heave", 2.5 * r); to("handleTop", me.handles + 16); to("handleBottom", me.handles + 16)
            later(rnd(380, 520), () => { to("heave", 0); to("handleTop", core.me.handles); to("handleBottom", core.me.handles) })
            sound("twitch", 0.6)
        } else if (name === "dart") {
            const s = side()
            to("eyeX", s); later(130, () => to("eyeX", -s)); later(270, () => to("eyeX", s * 0.6)); later(430, () => to("eyeX", 0))
            to("yaw", core.faceYaw + s * 9 * r); later(270, () => to("yaw", core.faceYaw - s * 7 * r)); later(520, () => to("yaw", core.faceYaw))
            sound("twitch", 0.45)
        } else if (name === "flinch") {
            to("pitch", core.facePitch + 13 * r); to("heave", 5 * r); to("lidTop", -0.25); to("lidBottom", -0.25); to("pupil", 0.6)
            to("handleTop", me.handles - 16); to("handleBottom", me.handles - 16)
            later(rnd(450, 700), () => core.rest())
            sound("twitch", 0.8)
        } else if (name === "widen") {
            to("lidTop", -0.25); to("lidBottom", -0.25); to("pupil", 1.45)
            later(rnd(600, 900), () => core.rest())
            sound("servo-s", 0.3)
        } else if (name === "squint") {
            to("lidTop", 0.66); to("lidBottom", 0.6); to("pupil", 0.8)
            later(rnd(700, 1100), () => core.rest())
            sound("servo-s", 0.3)
        } else if (name === "peer") {
            if (core.follows) face(1.15)
            else { core.faceYaw = side() * rnd(16, 30) * r; to("yaw", core.faceYaw); to("eyeX", Math.sign(core.faceYaw)) }
            to("roll", side() * rnd(7, 13) * r); to("pupil", 1.5); to("heave", -3 * r); to("lidTop", -0.15)
            later(rnd(900, 1500), () => { to("roll", 0); to("pupil", 1); to("heave", 0); to("lidTop", core.me.lids) })
            sound("servo-m", 0.55)
        } else if (name === "swagger") {
            core.faceYaw = side() * rnd(18, 28) * r
            to("yaw", core.faceYaw); to("roll", -Math.sign(core.faceYaw) * 6); to("pitch", 8); core.facePitch = 8
            later(1300, () => to("roll", 0))
            sound("servo-l", 0.6)
        } else if (name === "puff") {
            to("handleTop", me.handles + 26); to("handleBottom", me.handles + 26); to("pitch", core.facePitch + 9 * r); to("heave", 2.5)
            later(rnd(600, 900), () => core.rest())
            sound("servo-m", 0.6)
        }
        // `hold` is to keep still
        // Looking out of the screen, it comes back to that once a move that turned it away
        // has had its moment
        if (core.front && (core.faceYaw % 360 !== 0 || core.facePitch !== 0 || name === "glance")) {
            const n = ++core.turns
            later(1100, () => { if (n === core.turns) core.home() })
        }
    }

    /// Picks what to do next from the moves of the cast, by their weights
    function pick(moves) {
        let sum = 0
        for (const k in moves) sum += moves[k]
        let at = Math.random() * sum
        for (const k in moves) { at -= moves[k]; if (at <= 0) return k }
        return "glance"
    }
    Timer {
        id: beat
        running: core.visible && core.ready && !core.still && core.down > 0.9
        interval: 600
        repeat: true
        onTriggered: {
            const span = core.speaking ? core.me.talk : core.me.beat
            interval = core.rnd(span[0], span[1])
            if (Math.random() < core.me.blink * (core.speaking ? 0.6 : 1)) core.blink()
            core.act(core.pick(core.speaking ? core.me.speaking : core.me.idle))
        }
    }
    onWhoChanged: { core.faceYaw = 0; core.facePitch = 0; core.rest(); core.settle() }
    Component.onCompleted: { core.rest(); core.settle() }
    // It arrives with a look at who is there, and says goodbye with its handles
    onDownChanged: if (down >= 1 && !still) { rest(); if (follows) face(1) }

    FrameAnimation {
        running: core.visible && core.ready && !core.still
        onTriggered: {
            const dt = Math.min(0.05, frameTime)
            core.clock += dt
            // What is due of the moves that run
            if (core.todo.length > 0) {
                const due = core.todo.filter(t => t.at <= core.clock)
                if (due.length > 0) {
                    core.todo = core.todo.filter(t => t.at > core.clock)
                    for (const t of due) t.run()
                }
            }
            // The voice: as loud as it is said to be, else the flicker of someone talking. The
            // light follows it within a few hundredths of a second, what moves within half a
            // second: so a sentence lifts the handles and the head and lets them down again,
            // and no syllable makes them twitch
            let loud = 0
            if (core.speaking) {
                if (core.level >= 0) loud = core.level
                else { core.quiet -= dt; if (core.quiet <= 0) { core.quiet = core.rnd(0.07, 0.16); core.voiced = Math.random() < 0.2 ? 0.1 : core.rnd(0.35, 1) } loud = core.voiced }
            }
            core.voice += (loud - core.voice) * (1 - Math.exp(-dt / 0.05))
            core.sway += (loud - core.sway) * (1 - Math.exp(-dt / 0.5))
            const said = core.sway
            const snap = core.me.snap, damp = core.me.damp
            let step = dt
            while (step > 0) {
                const h = Math.min(step, 0.006)
                step -= h
                for (const p of core.parts) {
                    const k = core.springs[p] * snap
                    let want = core.goal[p]
                    // A sentence bows the head a little, lifts the handles and opens the eye
                    if (p === "pitch") want -= said * 4 * core.me.reach
                    else if (p === "heave") want -= said * 1.2
                    else if (p === "handleTop") want += said * 8
                    else if (p === "handleBottom") want += said * 4
                    else if (p === "pupil") want += said * 0.2
                    core.speed[p] += (k * (want - core[p]) - 2 * damp * Math.sqrt(k) * core.speed[p]) * h
                    core[p] += core.speed[p] * h
                }
            }
            // Only one that trembles (Anxiety, ApCast) shakes
            const t = core.clock, k = core.me.tremble
            core.shakeX = k * (Math.sin(t * 61) + 0.6 * Math.sin(t * 97 + 1))
            core.shakeZ = k * (Math.sin(t * 71 + 2) + 0.6 * Math.sin(t * 113))
            // Shut lids let no light out; a loud word makes it brighter, as the lights of the
            // cores in the game follow their voice
            const open = 1 - Math.max(0, Math.min(1, (core.lidTop + core.lidBottom) / 2))
            core.lit = (0.25 + 0.75 * open) * (core.speaking ? 0.85 + 0.6 * core.voice : 1)
            core.spin += dt * (core.who === "anxiety" ? 70 : core.who === "anger" ? 24 : core.who === "space" ? -40 : 8) * (core.speaking ? 2 : 1)
        }
    }

    // ---------------------------------------------------------------- the picture
    View3D {
        x: -core.roomLeft
        width: core.width + core.roomLeft + core.roomRight
        height: core.height + core.roomBottom
        // Only a picture: the pointer goes through it to whatever it hangs before
        containmentMask: QtObject { function contains(point: point): bool { return false } }
        environment: ExtendedSceneEnvironment {
            backgroundMode: SceneEnvironment.Transparent
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
            tonemapMode: SceneEnvironment.TonemapModeLinear
            // What glows harder than white blooms over what is around it: the eye over the
            // rim of its well and the edges of the lids, as in the game
            glowEnabled: true
            glowHDRMinimumValue: 1.7
            glowHDRScale: 1
            glowIntensity: 0.6
            glowStrength: 0.8
            glowBloom: 0
            glowQualityHigh: true
            glowBlendMode: ExtendedSceneEnvironment.GlowBlendMode.Additive
            glowLevel: ExtendedSceneEnvironment.GlowLevel.Two | ExtendedSceneEnvironment.GlowLevel.Three | ExtendedSceneEnvironment.GlowLevel.Four
            // A pale room all around, so that the rods and the metal have something to mirror
            lightProbe: Texture {
                textureData: ProceduralSkyTextureData {
                    skyTopColor: "#dfe4ee"; skyHorizonColor: "#f4f5f7"; groundBottomColor: "#565b66"; groundHorizonColor: "#b9bdc6"
                    sunEnergy: 0; textureQuality: ProceduralSkyTextureData.SkyTextureQualityMedium
                }
            }
            probeExposure: 0.55
        }
        // An eye that opens 30 degrees over the height of the item, and of what it sees more to
        // the sides and below: the same picture, cut wider
        FrustumCamera {
            readonly property real step: 2 * clipNear * Math.tan(15 * Math.PI / 180) / Math.max(1, core.height)
            // (a portrait from near enough that the face fills it, far enough that the handles
            // stay inside it as they wave and the core turns)
            position: Qt.vector3d(0, 0, core.portrait ? 94 : 190)
            clipNear: 1
            clipFar: 1000
            top: step * core.height / 2
            bottom: -step * (core.height / 2 + core.roomBottom)
            left: -step * (core.width / 2 + core.roomLeft)
            right: step * (core.width / 2 + core.roomRight)
        }
        DirectionalLight { eulerRotation: Qt.vector3d(-38, -32, 0); brightness: 1.35 }
        DirectionalLight { eulerRotation: Qt.vector3d(12, 145, 0); brightness: 0.45 }

        Node {
            id: stand
            // Hanging: from above the picture down to where it stops; the rods carry what bobs and
            // lunges. A portrait has no rods: it stays where it is, or it would leave its picture
            y: core.portrait ? 0 : -3 + core.lift + (1 - core.down) * 150 + core.heave
            z: core.portrait ? 0 : core.thrust
            // The front of the model looks along x; it turns to the picture
            eulerRotation.y: -90

            Loader3D {
                asynchronous: true
                id: hanger
                active: !core.portrait
                source: Qt.resolvedUrl("mount/Mount.qml")
            }
            // Without the hanger the core turns by itself
            Node {
                id: free
                eulerRotation: Qt.vector3d(core.roll + core.shakeX, core.yaw, core.pitch + core.shakeZ)
            }
            Loader3D {
                asynchronous: true
                id: figure
                source: core.model
                active: core.model.toString() !== ""
            }
            // The light of the eye, on the housing that looks around (join puts it there)
            Node {
                id: eyeFace
                // The housing the dome sits in glows in the colour of the eye, as the well
                // does in the game: its own picture, lit from within
                CustomMaterial {
                    id: wellLight
                    property TextureInput picture: TextureInput { texture: core.wellMap }
                    property color tint: core.tint
                    property real glow: 1.1 * Math.min(1.4, core.lit)
                    cullMode: Material.NoCulling
                    vertexShader: "eye/well.vert"
                    fragmentShader: "eye/well.frag"
                }
                // The eye of the model itself is the glass dome it lights from behind
                ApEye { id: eyeLight; design: core.me.eye; tint: core.tint; pupil: core.pupil; lit: core.lit; spin: core.spin; time: core.clock }
                // What the eye throws on its own lids and handles
                PointLight {
                    position: Qt.vector3d(17, 0, 0)
                    color: core.tint
                    brightness: 1.1 * core.lit
                    constantFade: 1; linearFade: 0; quadraticFade: 6
                }
            }
        }
    }

    // The parts of the figure and of the hanger, once both are there
    function join() {
        if (!figure.item) return
        const f = figure.item
        // The dome of the eye turns with its housing and shines with the eye of this one
        if (f.eyePart) {
            f.eyePart.materials = [eyeLight]
            f.eyePart.parent = f.eyeUnit || f
        }
        // (join runs once for the figure and once for the hanger: the second time the housing
        // already has its light)
        if (f.eyeUnit && f.eyeUnit.materials.length > 0 && f.eyeUnit.materials[0] !== wellLight) {
            core.wellMap = f.eyeUnit.materials[0].baseColorMap
            f.eyeUnit.materials = [wellLight]
        }
        eyeFace.parent = f.eyeUnit || f
        if (hanger.item) figure.parent = hanger.item.cradle
        else figure.parent = free
    }
    Connections { target: figure; function onLoaded() { core.join() } }
    Connections { target: hanger; function onLoaded() { core.join() } }
    component Turn: Binding { when: core.ready; restoreMode: Binding.RestoreNone }
    Turn { target: hanger.item ? hanger.item.swivel : null; property: "eulerRotation"; value: Qt.vector3d(0, core.yaw, 0) }
    Turn { target: hanger.item ? hanger.item.fork : null; property: "eulerRotation"; value: Qt.vector3d(core.roll + core.shakeX, 0, 0) }
    Turn { target: hanger.item ? hanger.item.cradle : null; property: "eulerRotation"; value: Qt.vector3d(0, 0, core.pitch + core.shakeZ) }
    // The cylinders the rods slide out of stay where they are while the rest bobs
    Turn { target: hanger.item ? hanger.item.sleeve : null; property: "y"; value: -34 - core.heave }
    // The model has its lids shut, as the game's core was built (`lidsShut` of the figure, set
    // by import.sh); open they stand 21.8 degrees up and down, as the game opens them. Shut,
    // each turns half a degree past the middle, so no light shows between them; the upper one
    // lies a hair further out and closes over the lower one. (A figure imported before has its
    // lids open: those reach 20 degrees from the middle.)
    readonly property real lidOpen: figure.item && figure.item.lidsShut === true ? 21.8 : 0
    readonly property real lidTravel: lidOpen > 0 ? lidOpen + 0.5 : 20.5
    Turn { target: figure.item ? figure.item.lidTop : null; property: "eulerRotation"; value: Qt.vector3d(core.slant, 0, core.lidOpen - core.lidTravel * core.lidTop) }
    Turn { target: figure.item ? figure.item.lidTop : null; property: "scale"; value: Qt.vector3d(1.012, 1.012, 1.012) }
    Turn { target: figure.item ? figure.item.lidBottom : null; property: "eulerRotation"; value: Qt.vector3d(-core.slant * 0.4, 0, -core.lidOpen + core.lidTravel * core.lidBottom) }
    Turn { target: figure.item ? figure.item.handleTop : null; property: "eulerRotation"; value: Qt.vector3d(0, 0, core.handleTop) }
    Turn { target: figure.item ? figure.item.handleBottom : null; property: "eulerRotation"; value: Qt.vector3d(0, 0, -core.handleBottom) }
    Turn { target: figure.item ? figure.item.eyeUnit : null; property: "eulerRotation"; value: Qt.vector3d(0, 11 * core.eyeX, 9 * core.eyeY) }
}
