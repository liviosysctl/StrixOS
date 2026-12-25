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
    property bool still: ApStyle.calm
    onStillChanged: if (core.still) { core.rest(); core.settle() }
    readonly property bool ready: figure.status === Loader3D.Ready && (core.portrait || hanger.status === Loader3D.Ready)
    readonly property var me: ApCast.of(who)
    /// The picture of the housing of the eye, for the light of its well
    property Texture wellMap: null
    /// blink, servo-s, servo-m, servo-l, nod, shimmy, twitch or spin; size 0 to 1
    signal moved(string kind, real size)

    // ---------------------------------------------------------------- what moves
    readonly property var parts: ["yaw", "pitch", "roll", "heave", "thrust", "lidTop", "lidBottom", "brow", "handleTop", "handleBottom", "eyeX", "eyeY", "pupil"]
    /// How stiff the spring of each part is; how much it is damped is the cast's (`damp`)
    readonly property var springs: ({
        yaw: 46, pitch: 78, roll: 64, heave: 70, thrust: 90, lidTop: 520, lidBottom: 520,
        brow: 130, handleTop: 150, handleBottom: 150, eyeX: 330, eyeY: 330, pupil: 170
    })
    /// The same for this one of the staff: { stiff, damp } by part
    readonly property var tuned: {
        const stiff = {}, damp = {}
        for (const p of parts) { stiff[p] = springs[p] * me.snap; damp[p] = 2 * me.damp * Math.sqrt(stiff[p]) }
        return { stiff: stiff, damp: damp }
    }
    /// Where each part wants to be, how fast it goes there, and where it is now: plain numbers,
    /// for they change with every frame and nothing is bound to them
    readonly property var goal: ({ yaw: 0, pitch: 0, roll: 0, heave: 0, thrust: 0, lidTop: 0, lidBottom: 0, brow: 0, handleTop: 0, handleBottom: 0, eyeX: 0, eyeY: 0, pupil: 1 })
    readonly property var speed: ({ yaw: 0, pitch: 0, roll: 0, heave: 0, thrust: 0, lidTop: 0, lidBottom: 0, brow: 0, handleTop: 0, handleBottom: 0, eyeX: 0, eyeY: 0, pupil: 0 })
    readonly property var now: ({ yaw: 0, pitch: 0, roll: 0, heave: 0, thrust: 0, lidTop: 0, lidBottom: 0, brow: 0, handleTop: 0, handleBottom: 0, eyeX: 0, eyeY: 0, pupil: 1 })
    /// The parts that are not at rest
    readonly property var awake: []
    // Where each part was put last: a part is only put anew once one could see it (`put`)
    property real yaw: 0
    property real pitch: 0
    property real roll: 0
    property real heave: 0
    property real thrust: 0
    property real lidTop: 0
    property real lidBottom: 0
    property real brow: 0
    property real handleTop: 0
    property real handleBottom: 0
    property real eyeX: 0
    property real eyeY: 0
    property real pupil: 1
    /// The shaking of one that trembles
    property real shakeX: 0
    property real shakeZ: 0
    /// How bright the eye is, what turns in it, and the time its cells shimmer by
    property real lit: 1
    property real spin: 0
    property real shimmer: 0
    property alias clock: life.clock
    /// Where it faces when nothing else turns it: a look around changes that
    property real faceYaw: 0
    property real facePitch: 0

    function to(part, value) {
        core.goal[part] = value
        if (core.awake.indexOf(part) < 0) core.awake.push(part)
    }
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
        for (const p of core.parts) { core.now[p] = core.goal[p]; core.speed[p] = 0 }
        core.awake.length = 0
        core.put(true)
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
    onFrontChanged: if (front) home()
    onWhoChanged: { core.faceYaw = 0; core.facePitch = 0; core.rest(); core.settle() }
    Component.onCompleted: { core.rest(); core.settle() }
    // It arrives with a look at who is there, and says goodbye with its handles
    onDownChanged: if (down >= 1 && !still) { rest(); if (follows) face(1) }

    // What it does by itself, and when
    ApCoreMoves { id: life; core: core }
    function act(name) { life.act(name) }
    function blink() { life.blink() }

    // ---------------------------------------------------------------- every frame
    /// Someone can see it: it is there, not drawn up, and not in a window that is hidden (the
    /// shell runs all day, and Aperture only now and then)
    readonly property bool seen: visible && ready && (portrait || down > 0.001) && Window.visibility !== Window.Hidden
    /// How loud the voice is, followed quickly (for the light of the eye) and slowly (for what
    /// moves: a sentence lifts the handles and the head, a syllable does not shake them)
    property real voice: 0
    property real sway: 0
    readonly property var swayed: ["pitch", "heave", "handleTop", "handleBottom", "pupil"]
    FrameAnimation {
        running: core.seen && !core.still
        onTriggered: core.tick(Math.min(0.05, frameTime))
    }
    /// How much of it is drawn. The first drawing of a figure is the dear one: its pictures go to
    /// the graphics card and its materials are made there, a sixth of a second in one piece. So
    /// it comes part by part, one to a frame, while it is still on its way down to where one sees
    /// it: the room it mirrors (a speck of nothing makes that be drawn), then the hanger, the
    /// housing of its eye, its shell, its lids and handles, and the eye. (A portrait is not on
    /// its way: it is seen once all of it is there.)
    property int frames: 0
    readonly property int stage: still ? 6 : frames
    readonly property bool whole: stage >= 6
    function tick(dt) {
        if (core.frames < 6) core.frames++
        life.pass(dt)
        // The voice: as loud as it is said to be, else the flicker of someone talking. The
        // light follows it within a few hundredths of a second, what moves within half a
        // second: so a sentence lifts the handles and the head and lets them down again,
        // and no syllable makes them twitch
        let said = core.sway
        if (core.speaking || said > 0) {
            const loud = core.speaking ? life.voice(dt, core.level) : 0
            core.voice += (loud - core.voice) * (1 - Math.exp(-dt / 0.05))
            said += (loud - said) * (1 - Math.exp(-dt / 0.5))
            if (!core.speaking && said < 0.0005) { said = 0; core.voice = 0 }
            core.sway = said
            for (const p of core.swayed) if (core.awake.indexOf(p) < 0) core.awake.push(p)
        }
        if (core.awake.length > 0) core.spring(dt, said)
        core.put(false)
        core.shine(dt)
    }
    /// The parts that are awake, a frame further on their springs; one that has arrived sleeps
    function spring(dt, said) {
        const now = core.now, speed = core.speed, goal = core.goal, awake = core.awake, stiff = core.tuned.stiff, damp = core.tuned.damp
        for (let i = awake.length - 1; i >= 0; i--) {
            const p = awake[i], k = stiff[p], c = damp[p]
            let want = goal[p], at = now[p], v = speed[p], left = dt
            // A sentence bows the head a little, lifts the handles and opens the eye
            if (said > 0) {
                if (p === "pitch") want -= said * 4 * core.me.reach
                else if (p === "heave") want -= said * 1.2
                else if (p === "handleTop") want += said * 8
                else if (p === "handleBottom") want += said * 4
                else if (p === "pupil") want += said * 0.2
            }
            while (left > 0) {
                const h = left < 0.006 ? left : 0.006
                left -= h
                v += (k * (want - at) - c * v) * h
                at += v * h
            }
            if (Math.abs(want - at) < 0.0002 && Math.abs(v) < 0.001) { at = want; v = 0; awake.splice(i, 1) }
            now[p] = at; speed[p] = v
        }
    }
    /// The light of its eye. Shut lids let no light out; a loud word makes it brighter, as the
    /// lights of the cores in the game follow their voice. What turns in the eye goes on a third
    /// of a pixel at a time and the cells shimmer thirty times a second: in between nothing in
    /// the picture has changed, and it is not drawn again
    property real turned: 0
    readonly property real spinStep: 1.4 / Math.max(1, view.unit)
    function shine(dt) {
        const open = 1 - Math.max(0, Math.min(1, (core.now.lidTop + core.now.lidBottom) / 2))
        const lit = (0.25 + 0.75 * open) * (core.speaking ? 0.85 + 0.6 * core.voice : 1)
        if (Math.abs(lit - core.lit) > 0.003) core.lit = lit
        core.turned += dt * (core.who === "anxiety" ? 70 : core.who === "anger" ? 24 : core.who === "space" ? -40 : 8) * (core.speaking ? 2 : 1)
        if (Math.abs(core.turned) >= core.spinStep || life.clock - core.shimmer > 0.033) {
            core.spin += core.turned
            core.turned = 0
            core.shimmer = life.clock
        }
    }
    function off(a, b, least) { return a - b > least || b - a > least }
    /// Every part to where it is now, if it is further from where it was put than one can see (a
    /// fiftieth of a degree or a hundredth of a unit, which is less than a tenth of a pixel);
    /// `all` puts each of them anew
    function put(all) {
        const n = core.now, h = hanger.item, f = figure.item
        // Only one that trembles (Anxiety, ApCast) shakes
        const k = core.still ? 0 : core.me.tremble, shaken = k > 0 || core.shakeX !== 0
        if (shaken) {
            const t = life.clock
            core.shakeX = k * (Math.sin(t * 61) + 0.6 * Math.sin(t * 97 + 1))
            core.shakeZ = k * (Math.sin(t * 71 + 2) + 0.6 * Math.sin(t * 113))
        }
        if (all || core.off(n.heave, core.heave, 0.01)) {
            core.heave = n.heave
            // The cylinders the rods slide out of stay where they are while the rest bobs
            if (h) h.sleeve.y = -34 - n.heave
        }
        if (all || core.off(n.thrust, core.thrust, 0.01)) core.thrust = n.thrust
        const yaw = all || core.off(n.yaw, core.yaw, 0.02), roll = all || core.off(n.roll, core.roll, 0.02), pitch = all || core.off(n.pitch, core.pitch, 0.02)
        if (yaw) core.yaw = n.yaw
        if (roll) core.roll = n.roll
        if (pitch) core.pitch = n.pitch
        if (h) {
            if (yaw) h.swivel.eulerRotation = Qt.vector3d(0, n.yaw, 0)
            if (roll || shaken) h.fork.eulerRotation = Qt.vector3d(n.roll + core.shakeX, 0, 0)
            if (pitch || shaken) h.cradle.eulerRotation = Qt.vector3d(0, 0, n.pitch + core.shakeZ)
        } else if (yaw || roll || pitch || shaken) free.eulerRotation = Qt.vector3d(n.roll + core.shakeX, n.yaw, n.pitch + core.shakeZ)
        if (all || core.off(n.pupil, core.pupil, 0.002)) core.pupil = n.pupil
        const brow = all || core.off(n.brow, core.brow, 0.02), top = brow || core.off(n.lidTop, core.lidTop, 0.0005), bottom = top || core.off(n.lidBottom, core.lidBottom, 0.0005)
        if (brow) core.brow = n.brow
        if (top) core.lidTop = n.lidTop
        if (bottom) core.lidBottom = n.lidBottom
        const upper = all || core.off(n.handleTop, core.handleTop, 0.02), lower = all || core.off(n.handleBottom, core.handleBottom, 0.02), eye = all || core.off(n.eyeX, core.eyeX, 0.001) || core.off(n.eyeY, core.eyeY, 0.001)
        if (upper) core.handleTop = n.handleTop
        if (lower) core.handleBottom = n.handleBottom
        if (eye) { core.eyeX = n.eyeX; core.eyeY = n.eyeY }
        if (!f) return
        if (top && f.lidTop) f.lidTop.eulerRotation = Qt.vector3d(core.slant, 0, core.lidOpen - core.lidTravel * n.lidTop)
        if (bottom && f.lidBottom) f.lidBottom.eulerRotation = Qt.vector3d(-core.slant * 0.4, 0, -core.lidOpen + core.lidTravel * n.lidBottom)
        if (upper && f.handleTop) f.handleTop.eulerRotation = Qt.vector3d(0, 0, n.handleTop)
        if (lower && f.handleBottom) f.handleBottom.eulerRotation = Qt.vector3d(0, 0, -n.handleBottom)
        if (eye && f.eyeUnit) f.eyeUnit.eulerRotation = Qt.vector3d(0, 11 * n.eyeX, 9 * n.eyeY)
    }
    /// How slanted the upper lid is: as much as the brow says, less as the lids close, so that
    /// shut lids meet all along and nothing of the eye shows between them
    readonly property real slant: brow * Math.max(0, Math.min(1, (1 - lidTop) / 0.35))
    // The model has its lids shut, as the game's core was built (`lidsShut` of the figure, set
    // by import.sh); open they stand 21.8 degrees up and down, as the game opens them. Shut,
    // each turns half a degree past the middle, so no light shows between them; the upper one
    // lies a hair further out and closes over the lower one. (A figure imported before has its
    // lids open: those reach 20 degrees from the middle.)
    readonly property real lidOpen: figure.item && figure.item.lidsShut === true ? 21.8 : 0
    readonly property real lidTravel: lidOpen > 0 ? lidOpen + 0.5 : 20.5

    /// Where a leader from the right ends at it, in the coordinates of its item: on the rim of its
    /// round body, at the height `rimAt` of the item (its middle, if that is not said). It follows
    /// the core as it bobs and lunges, in steps of half a pixel
    property real rimAt: NaN
    readonly property point rim: {
        const k = view.unit * view.far / (view.far - stand.z), r = 15.9 * k
        const y = core.height / 2 - stand.y * k
        const by = isNaN(core.rimAt) ? 0 : Math.max(-0.8 * r, Math.min(0.8 * r, core.rimAt - y))
        return Qt.point(Math.round(2 * (core.width / 2 + Math.sqrt(r * r - by * by))) / 2, Math.round(2 * (y + by)) / 2)
    }

    // ---------------------------------------------------------------- the picture
    View3D {
        id: view
        /// From how far the eye sees it, and how large a unit of the model is from there: a
        /// portrait from near enough that the face fills it, far enough that the handles stay
        /// inside it as they wave and the core turns
        readonly property real far: core.portrait ? 94 : 190
        readonly property real unit: core.height / 2 / (far * Math.tan(15 * Math.PI / 180))
        x: -core.roomLeft
        width: core.width + core.roomLeft + core.roomRight
        height: core.height + core.roomBottom
        visible: core.portrait || core.down > 0.001
        opacity: core.whole || !core.portrait ? 1 : 0.002
        // Only a picture: the pointer goes through it to whatever it hangs before
        containmentMask: QtObject { function contains(point: point): bool { return false } }
        camera: eye
        environment: ApRoom3D {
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
        }
        // An eye that opens 30 degrees over the height of the item, and of what it sees more to
        // the sides and below: the same picture, cut wider
        FrustumCamera {
            id: eye
            readonly property real step: 2 * clipNear * Math.tan(15 * Math.PI / 180) / Math.max(1, core.height)
            position: Qt.vector3d(0, 0, view.far)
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
                visible: core.stage >= 2
                source: Qt.resolvedUrl("mount/Mount.qml")
            }
            Model {
                visible: core.stage === 1
                source: "#Rectangle"
                scale: Qt.vector3d(0.001, 0.001, 0.001)
                materials: DefaultMaterial { lighting: DefaultMaterial.NoLighting }
            }
            // Without the hanger the core turns by itself
            Node { id: free }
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
                ApEye { id: eyeLight; design: core.me.eye; tint: core.tint; pupil: core.pupil; lit: core.lit; spin: core.spin; time: core.shimmer }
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
        if (f.eyeUnit) f.eyeUnit.visible = Qt.binding(() => core.stage >= 3)
        if (f.shell) f.shell.visible = Qt.binding(() => core.stage >= 4)
        // The panes in the sides of the shell are so clear that they mirror the light behind the
        // core as one point, which would bloom like an eye: a little duller, and it is a sheen
        if (f.shell && f.shell.materials.length > 1) f.shell.materials[1].roughness = 0.45
        for (const p of [f.lidTop, f.lidBottom, f.handleTop, f.handleBottom]) if (p) p.visible = Qt.binding(() => core.stage >= 5)
        if (f.eyePart) f.eyePart.visible = Qt.binding(() => core.stage >= 6)
        if (f.lidTop) f.lidTop.scale = Qt.vector3d(1.012, 1.012, 1.012)
        core.hang()
        again.passed = 0
        again.start()
        core.put(true)
    }
    /// The core into the cradle of its hanger, and the light onto the housing of its eye. A node
    /// that is moved under one Qt Quick 3D has not drawn yet stays where it was (it forgets the
    /// move), and the arm would turn without the core: so both are moved again once a frame has
    /// passed and all of it has been drawn
    function hang() {
        figure.parent = free
        if (hanger.item) figure.parent = hanger.item.cradle
        eyeFace.parent = free
        eyeFace.parent = figure.item.eyeUnit || figure.item
    }
    FrameAnimation {
        id: again
        property int passed: 0
        onTriggered: if (++passed > 2) { stop(); if (figure.item) core.hang() }
    }
    Connections { target: figure; function onLoaded() { core.join() } }
    Connections { target: hanger; function onLoaded() { core.join() } }
}
