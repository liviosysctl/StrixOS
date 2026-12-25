// Atlas or P-body, the two robots of the co-op game of Portal 2, in three dimensions: two of the
// staff, and the only ones who come from below. They walk into the screen from its lower edge
// on their own legs, away from who sits there and up into the picture, come round to face him
// where their item stands, say what they have to say (they do not talk: the plate beside them
// carries the line, and the host plays their own chirps with it), and walk out the way they
// came, towards him and down out of the picture.
//
// The figure is the model import.sh of ApertureAssets made (Atlas.qml or Pbody.qml), and every
// move it makes is the game's own: Clips.qml beside the model holds the animations of the game
// for these two, frame by frame (how they run, how they stand, their gestures). The run is played
// in place and the figure is carried along its way exactly as far as the game says one cycle
// carries it, so the feet stand where they are put; how far it has come sets where in its cycle
// it is. Starting and stopping, standing and gesturing are blends between the game's clips.
// On top of them the shell turns what carries the eye (Atlas's ball, P-body's core): to who
// sits there (`front`) or where `lookX`, `lookY` say, now and then aside or askew while it
// stands, and with its voice while it speaks.
//
// It walks on a floor seen from a little above, as the slide's building is, with the same two
// lights as the other figures. Its picture reaches beyond its item: to the sides and above as
// far as `roomLeft`, `roomRight`, `roomTop` say, and below down to the lower edge of the window
// (`roomBottom`), the edge it comes in from and goes out by, and the only one that cuts it.
//
// `here` true: it walks in and stays (`arrived` once it stands); false: it walks out (`away`
// once it is out of sight). `moved` says when a motor of it would be heard (servo-s when what
// carries its eye turns, servo-m when it begins a gesture), `stepped` every footfall.
//   ApBot3D { model: "file:///…/atlas/Atlas.qml"; who: "atlas"; here: true; speaking: true }
import QtQuick
import QtQuick3D

Item {
    id: bot

    /// The QML file of the figure
    property url model
    /// atlas or pbody
    property string who: "atlas"
    property bool here: true
    readonly property bool arrived: bot.where === "stand"
    readonly property bool away: bot.where === "away"
    readonly property bool ready: figure.status === Loader3D.Ready && bot.moves !== null && bot.turns.length > 0
    /// Its figure cannot be shown: the file is not there or not whole, or its moves are not
    readonly property bool broken: figure.status === Loader3D.Error || (bot.model.toString() !== "" && bot.moves === null)
    property bool speaking: false
    /// How loud its voice is right now, 0 to 1, where that is known (-1: it is not)
    property real level: -1
    /// It looks straight out of the screen at who sits there, and not to `lookX`, `lookY`
    property bool front: true
    /// Where it looks when not `front`: -1 to 1 from left to right, and from the top of the
    /// screen to its foot
    property real lookX: 0
    property real lookY: 0
    /// It is where `here` says at once, without walking: for a picture
    property bool instant: false
    /// Nothing moves by itself: for a picture of one pose
    property bool still: ApStyle.calm
    onStillChanged: if (bot.still) { bot.start() }
    /// More room around the item, in pixels, where the figure is drawn too: what reaches out
    /// beyond the item (an arm, the head on the way in) is not cut off. Below, by default, down
    /// to the lower edge of the window
    property real roomLeft: 1.4 * height
    property real roomRight: 1.4 * height
    property real roomTop: 0.35 * height
    property real roomBottom: -1
    /// servo-s or servo-m; size 0 to 1
    signal moved(string kind, real size)
    /// A foot came down
    signal stepped()

    // ---------------------------------------------------------------- the view
    /// How many degrees from above the floor is seen
    readonly property real tilt: 20
    /// How many units of the models (inches of the game) the height of the item shows where the
    /// figure stands: P-body, the taller, fills four fifths of it
    readonly property real span: 104
    readonly property real distance: 1000
    /// The height the eye looks at over where the figure stands: its feet are a little above
    /// the lower edge of the item, so a foot set forward stays inside it
    readonly property real aimY: 0.44 * span
    readonly property real below: roomBottom >= 0 ? roomBottom : autoBelow
    property real autoBelow: 0
    function measureBelow() {
        const w = bot.Window.window
        if (!w) return
        const foot = bot.mapToItem(null, 0, bot.height).y
        bot.autoBelow = Math.max(0, w.height - foot)
    }
    Component.onCompleted: { measureBelow(); loadMoves() }
    onHeightChanged: measureBelow()
    onYChanged: measureBelow()

    /// Where a point of the floor's space lands in the item, in pixels from its top
    function screenY(x, y, z) {
        const t = bot.tilt * Math.PI / 180
        const cy = bot.aimY + bot.distance * Math.sin(t), cz = bot.distance * Math.cos(t)
        const dy = y - cy, dz = z - cz
        const up = dy * Math.cos(t) - dz * Math.sin(t)
        const depth = -dy * Math.sin(t) - dz * Math.cos(t)
        const tanA = bot.span * Math.cos(t) / 2 / bot.distance
        return bot.height / 2 - up / depth * (bot.height / 2) / tanA
    }
    function screenX(x, y, z) {
        const t = bot.tilt * Math.PI / 180
        const cy = bot.aimY + bot.distance * Math.sin(t), cz = bot.distance * Math.cos(t)
        const depth = -(y - cy) * Math.sin(t) - (z - cz) * Math.cos(t)
        const tanA = bot.span * Math.cos(t) / 2 / bot.distance
        return bot.width / 2 + x / depth * (bot.height / 2) / tanA
    }

    // ---------------------------------------------------------------- the moves of the game
    property var moves: null
    property var turns: []
    property var slides: []
    property var nodes: ({})
    onModelChanged: loadMoves()
    function loadMoves() {
        bot.moves = null
        const url = bot.model.toString()
        if (url === "") return
        const c = Qt.createComponent(url.replace(/[^/]*$/, "Clips.qml"))
        if (c.status !== Component.Ready) { console.warn("ApBot3D: no moves beside " + url + ": " + c.errorString()); return }
        const o = c.createObject(bot)
        bot.moves = o.data
        o.destroy()
        bind()
    }
    function find(node, name, into) {
        if (node.objectName) into[node.objectName] = node
        for (const c of node.children) find(c, name, into)
    }
    /// The joints of the loaded figure by their names
    function bind() {
        if (!bot.moves || figure.status !== Loader3D.Ready) return
        const all = {}
        find(figure.item, "", all)
        const turns = [], slides = []
        for (const n of bot.moves.turns) turns.push(all[n] || null)
        for (const n of bot.moves.slides) slides.push(all[n] || null)
        const p = bot.moves.parts
        bot.nodes = { head: all[p.head] || null, eye: all[p.eye] || null }
        bot.joints = all
        bot.feet = p.feet.map(n => all[n]).filter(n => !!n)
        bot.headAt = bot.moves.turns.indexOf(p.head)
        bot.slides = slides
        bot.turns = turns
        bot.rot = new Float64Array(turns.length * 4)
        bot.pos = new Float64Array(slides.length * 3)
        bot.mixRot = new Float64Array(turns.length * 4)
        bot.mixPos = new Float64Array(slides.length * 3)
        bot.putRot = new Float64Array(turns.length * 4)
        bot.putPos = new Float64Array(slides.length * 3).fill(1e9)
        // Where its feet are when it stands: the floor they come down on
        const walkW = bot.walkW
        bot.walkW = 0
        bot.pose()
        bot.walkW = walkW
        bot.footFloor = Math.min(...bot.feet.map(n => n.scenePosition.y))
        bot.start()
    }
    property int headAt: -1
    property var joints: ({})
    /// A joint of the figure by its name (for a workbench that measures it)
    function joint(name) { return bot.joints[name] || null }
    property var rot: null
    property var pos: null
    property var mixRot: null
    property var mixPos: null
    /// How the joints were put last: one is only put anew once one could see it (its whole limb
    /// is worked out again for every joint that is written)
    property var putRot: null
    property var putPos: null

    /// One frame of a clip, between two of its frames, into `r` and `p`
    function sample(clip, frame, r, p) {
        const c = bot.moves.clips[clip]
        const n = c.frames
        const f = Math.max(0, Math.min(n - 1, frame))
        const a = Math.floor(f), b = Math.min(n - 1, a + 1), k = f - a
        const nt = bot.turns.length, ns = bot.slides.length
        const R = c.rot, P = c.pos
        for (let j = 0; j < nt; j++) {
            const i = (a * nt + j) * 4, o = (b * nt + j) * 4
            let x = R[i], y = R[i + 1], z = R[i + 2], w = R[i + 3]
            if (k > 0) {
                const s = (x * R[o] + y * R[o + 1] + z * R[o + 2] + w * R[o + 3]) < 0 ? -1 : 1
                x += (s * R[o] - x) * k; y += (s * R[o + 1] - y) * k; z += (s * R[o + 2] - z) * k; w += (s * R[o + 3] - w) * k
            }
            r[j * 4] = x; r[j * 4 + 1] = y; r[j * 4 + 2] = z; r[j * 4 + 3] = w
        }
        for (let j = 0; j < ns; j++) {
            const i = (a * ns + j) * 3, o = (b * ns + j) * 3
            p[j * 3] = P[i] + (P[o] - P[i]) * k
            p[j * 3 + 1] = P[i + 1] + (P[o + 1] - P[i + 1]) * k
            p[j * 3 + 2] = P[i + 2] + (P[o + 2] - P[i + 2]) * k
        }
    }
    /// `r`, `p` towards `r2`, `p2` by w
    function blend(r, p, r2, p2, w) {
        if (w <= 0) return
        for (let j = 0; j < r.length; j += 4) {
            const s = (r[j] * r2[j] + r[j + 1] * r2[j + 1] + r[j + 2] * r2[j + 2] + r[j + 3] * r2[j + 3]) < 0 ? -1 : 1
            r[j] += (s * r2[j] - r[j]) * w; r[j + 1] += (s * r2[j + 1] - r[j + 1]) * w
            r[j + 2] += (s * r2[j + 2] - r[j + 2]) * w; r[j + 3] += (s * r2[j + 3] - r[j + 3]) * w
        }
        for (let j = 0; j < p.length; j++) p[j] += (p2[j] - p[j]) * w
    }
    /// How many frames one cycle of a clip has (the last frame of a loop is its first again)
    function cycle(clip) { return bot.moves.clips[clip].frames - 1 }

    // ---------------------------------------------------------------- the two characters
    /// How each moves. Atlas is short and round and goes about it plainly: few gestures, slow,
    /// a nod with his words. P-body is tall and thin and eager: she gestures often and quickly,
    /// tilts and bobs her head as she speaks. `gestures` are clips and the part of each played
    /// (from, to in frames of the game), `pace` how fast they are played, `apart` how long it
    /// rests between two while it speaks (s)
    readonly property var character: ({
        atlas: { walk: 0.85, pace: 0.9, hello: ["wave", 8, 120], gestures: [["shrug", 0, 86], ["thumbs", 0, 87]], apart: [3.5, 7], nod: 3, tilt: 5, bob: 0 },
        pbody: { walk: 0.85, pace: 1.1, hello: ["wave", 6, 118], gestures: [["wave", 6, 118], ["laugh", 0, 93], ["thumbs", 0, 107], ["shrug", 0, 76]], apart: [1.4, 3.2], nod: 5, tilt: 10, bob: 1 }
    })
    readonly property var me: bot.character[bot.who] || bot.character.atlas

    // ---------------------------------------------------------------- where it goes
    /// away, in (walking in), stand, out (walking out)
    property string where: "away"
    /// Its way as points of the floor ({ x, z, heading, at } every few units) and how far along
    property var way: []
    property real along: 0
    property real wayLength: 0
    property real px: 0
    property real pz: 0
    /// Where it faces: degrees about the vertical, 0 to who sits there
    property real heading: 0
    /// How far it is in its cycle of steps, 0 to 1, and how much of the walk is in its pose
    property real stepPhase: 0
    property real walkW: 0
    property real idleT: 0
    /// The gesture it is making: { clip, from, to, t } (frames), and how much of it is in the pose
    property var gesture: null
    property real gestureW: 0
    property real rest: 0

    /// A way of Bézier: from a point and a heading to a point and a heading, as points every few
    /// units with their heading and how far along they are
    function bezier(x0, z0, h0, x3, z3, h3, reach0, reach3) {
        const d0 = [Math.sin(h0 * Math.PI / 180), Math.cos(h0 * Math.PI / 180)]
        const d3 = [Math.sin(h3 * Math.PI / 180), Math.cos(h3 * Math.PI / 180)]
        const p = [[x0, z0], [x0 + d0[0] * reach0, z0 + d0[1] * reach0], [x3 - d3[0] * reach3, z3 - d3[1] * reach3], [x3, z3]]
        const out = []
        let at = 0, lx = x0, lz = z0
        const n = 160
        for (let i = 0; i <= n; i++) {
            const t = i / n, u = 1 - t
            const x = u * u * u * p[0][0] + 3 * u * u * t * p[1][0] + 3 * u * t * t * p[2][0] + t * t * t * p[3][0]
            const z = u * u * u * p[0][1] + 3 * u * u * t * p[1][1] + 3 * u * t * t * p[2][1] + t * t * t * p[3][1]
            const dx = 3 * u * u * (p[1][0] - p[0][0]) + 6 * u * t * (p[2][0] - p[1][0]) + 3 * t * t * (p[3][0] - p[2][0])
            const dz = 3 * u * u * (p[1][1] - p[0][1]) + 6 * u * t * (p[2][1] - p[1][1]) + 3 * t * t * (p[3][1] - p[2][1])
            at += Math.hypot(x - lx, z - lz)
            lx = x; lz = z
            out.push({ x: x, z: z, heading: Math.atan2(dx, dz) * 180 / Math.PI, at: at })
        }
        return out
    }
    /// How far towards who sits there a figure must stand to be out of sight under the lower
    /// edge of the window, head and all, at a side of x
    function hiddenAt(x) {
        let z = 0
        while (z < 3000 && bot.screenY(x, 95, z) < bot.height + bot.below + 6) z += 10
        return z
    }
    /// Which side it comes from and leaves to: the side of the window with more room
    property real side: -1
    function chooseSide() {
        const w = bot.Window.window
        if (!w) return
        bot.side = bot.mapToItem(null, bot.width / 2, 0).x < w.width / 2 ? 1 : -1
    }
    function start() {
        if (!bot.ready) return
        bot.measureBelow()
        if (bot.instant || bot.still) {
            bot.where = bot.here ? "stand" : "away"
            bot.px = 0; bot.pz = 0; bot.heading = 0; bot.walkW = 0
            bot.pose()
            return
        }
        if (bot.here) walkIn()
    }
    onHereChanged: {
        if (!bot.ready) return
        if (bot.instant || bot.still) { start(); return }
        if (bot.here && (bot.where === "away" || bot.where === "out")) walkIn()
        else if (!bot.here && (bot.where === "stand" || bot.where === "in")) walkOut()
    }
    function walkIn() {
        bot.measureBelow()
        if (bot.where === "out") {
            // It turns back where it is
            const chord = Math.hypot(bot.px, bot.pz)
            bot.way = bezier(bot.px, bot.pz, bot.heading, 0, 0, 0, 0.55 * chord, 0.5 * chord)
        } else {
            // From under the lower edge, off to one side, straight up into the picture, then
            // round in one even half circle, so that it comes to its place walking towards who
            // sits there. The bend is the same all the way round: a sharper one would turn it on
            // its planted foot
            bot.chooseSide()
            const r = 0.48 * bot.span
            const x0 = bot.side * 2 * r
            const z0 = hiddenAt(x0) + 20
            const w = []
            let at = 0
            for (let z = z0; z > 0; z -= 4) { w.push({ x: x0, z: z, heading: 180, at: at }); at += 4 }
            if (w.length) at = w[w.length - 1].at + w[w.length - 1].z
            const n = 60
            for (let i = 0; i <= n; i++) {
                const phi = Math.PI * (1 + i / n)
                w.push({ x: bot.side * r * (1 - Math.cos(phi)), z: r * Math.sin(phi), heading: bot.side * Math.atan2(Math.sin(phi), Math.cos(phi)) * 180 / Math.PI, at: at + Math.PI * r * i / n })
            }
            bot.way = w
            bot.stepPhase = Math.random()
            bot.walkW = 1
            bot.offX = 0; bot.offZ = 0
            bot.lock = -1
        }
        bot.wayLength = bot.way[bot.way.length - 1].at
        bot.along = 0
        bot.gesture = null
        bot.where = "in"
    }
    function walkOut() {
        // Towards who sits there, veering to the side it came from, until it is out of sight
        // It sets off from where it stands, a little off its place
        bot.px += bot.offX; bot.pz += bot.offZ
        bot.offX = 0; bot.offZ = 0
        bot.lock = -1
        const x3 = bot.side * 0.75 * bot.span
        const z3 = hiddenAt(x3) + 20
        const chord = Math.hypot(x3 - bot.px, z3 - bot.pz)
        bot.way = bezier(bot.px, bot.pz, bot.heading, x3, z3, bot.side * 24, 0.35 * chord, 0.3 * chord)
        bot.wayLength = bot.way[bot.way.length - 1].at
        bot.along = 0
        bot.where = "out"
    }
    /// Where on its way it is
    function follow() {
        const w = bot.way
        let i = 1
        while (i < w.length - 1 && w[i].at < bot.along) i++
        const a = w[i - 1], b = w[i]
        const k = b.at > a.at ? Math.max(0, Math.min(1, (bot.along - a.at) / (b.at - a.at))) : 1
        bot.px = a.x + (b.x - a.x) * k
        bot.pz = a.z + (b.z - a.z) * k
        let dh = b.heading - a.heading
        while (dh > 180) dh -= 360
        while (dh < -180) dh += 360
        bot.heading = a.heading + dh * k
    }

    // ---------------------------------------------------------------- what carries its eye
    // Turns on top of the clips, in degrees in the figure's own axes (yaw about the vertical,
    // pitch up, roll to its right), each on a spring
    property var look: ({ yaw: 0, pitch: 0, roll: 0 })
    property var lookRate: ({ yaw: 0, pitch: 0, roll: 0 })
    /// A glance or a tilt of its own, on top of where it looks
    readonly property var none: ({ yaw: 0, pitch: 0, roll: 0 })
    property var own: none
    property real ownUntil: 0
    property real clock: 0
    property real loud: 0
    property real voiced: 0
    property real quiet: 0
    function rnd(a, b) { return a + Math.random() * (b - a) }
    /// Where it looks: at who sits there, up at the screen from where it stands, else at lookX,
    /// lookY; on its way it looks where it goes
    /// (yaw and pitch, into `aimed`: worked out in every frame)
    readonly property var aimed: [0, 0]
    function aim() {
        const a = bot.aimed
        a[0] = 0
        if (bot.where === "in" || bot.where === "out") a[1] = 4
        else if (bot.front) a[1] = bot.tilt + 2
        else { a[0] = -38 * Math.max(-1, Math.min(1, bot.lookX)); a[1] = bot.tilt - 28 * Math.max(-1, Math.min(1, bot.lookY)) }
        return a
    }
    /// Now and then, while it stands, a move of its own: a glance aside, its head askew, a look
    /// down and back
    function liveOn() {
        const s = bot.speaking
        const r = Math.random()
        if (s) {
            if (r < 0.5) bot.own = { yaw: 0, pitch: bot.rnd(-3, 3), roll: (Math.random() < 0.5 ? -1 : 1) * bot.rnd(0.4, 1) * bot.me.tilt }
            else bot.own = { yaw: bot.rnd(-6, 6), pitch: 0, roll: 0 }
            bot.ownUntil = bot.clock + bot.rnd(0.8, 1.8)
        } else if (r < 0.35) {
            bot.own = { yaw: (Math.random() < 0.5 ? -1 : 1) * bot.rnd(14, 26), pitch: bot.rnd(-8, 2), roll: 0 }
            bot.ownUntil = bot.clock + bot.rnd(0.9, 1.7)
            bot.moved("servo-s", 0.5)
        } else if (r < 0.6) {
            bot.own = { yaw: 0, pitch: bot.rnd(-2, 2), roll: (Math.random() < 0.5 ? -1 : 1) * bot.rnd(0.5, 1) * bot.me.tilt }
            bot.ownUntil = bot.clock + bot.rnd(1.2, 2.4)
            bot.moved("servo-s", 0.35)
        } else if (r < 0.72) {
            bot.own = { yaw: bot.rnd(-10, 10), pitch: -bot.rnd(10, 16), roll: 0 }
            bot.ownUntil = bot.clock + bot.rnd(0.8, 1.4)
            bot.moved("servo-s", 0.4)
        }
    }
    property real nextLife: 2
    property real nextGesture: 0
    property bool greeted: false
    onSpeakingChanged: {
        if (bot.speaking && bot.where === "stand" && !bot.gesture) bot.nextGesture = bot.clock + (bot.greeted ? bot.rnd(0.3, 0.9) : 0.25)
    }
    onArrivedChanged: if (bot.arrived) { bot.greeted = false; bot.nextGesture = bot.clock + (bot.speaking ? 0.25 : 999999) }
    function gestureNow(g) {
        bot.gesture = { clip: g[0], from: g[1], to: g[2], t: g[1] }
        bot.moved("servo-m", 0.6)
    }

    // ---------------------------------------------------------------- every frame
    /// Someone can see it: it is there, and not in a window that is hidden
    readonly property bool seen: visible && ready && where !== "away" && Window.visibility !== Window.Hidden
    FrameAnimation {
        running: bot.seen && !bot.still
        onTriggered: bot.tick(Math.min(0.05, frameTime))
    }
    function tick(dt) {
        bot.clock += dt
        const fps = bot.moves.fps
        if (bot.where === "in" || bot.where === "out") bot.measureBelow()
        // ---- the way
        const walk = bot.moves.clips.walk
        const stride = Math.hypot(walk.move[0], walk.move[1], walk.move[2])
        const speed = stride / (cycle("walk") / fps) * bot.me.walk
        if (bot.where === "in") {
            const left = bot.wayLength - bot.along
            // It slows over its last steps, and the run gives way to standing as it stops
            const v = speed * Math.max(0.3, Math.min(1, left / 60))
            const ds = Math.min(left, v * dt)
            bot.along += ds
            advance(ds / stride)
            bot.walkW = Math.min(bot.walkW, Math.max(0, Math.min(1, (left - ds) / 34)))
            follow()
            if (bot.along >= bot.wayLength - 0.01) { bot.where = "stand"; bot.walkW = 0; bot.idleT = 0; bot.settleUntil = bot.clock + 0.6 }
        } else if (bot.where === "out") {
            // Off from standing: the run comes in over its first steps
            const v = speed * Math.min(1, 0.35 + bot.along / 50)
            const ds = v * dt
            bot.along += ds
            advance(ds / stride)
            bot.walkW = Math.min(1, bot.walkW + dt / 0.35)
            follow()
            if (bot.along >= bot.wayLength) { bot.where = "away"; return }
        }
        // ---- standing: the game's idle, at a pace that varies a little, so it never repeats
        bot.idleT = (bot.idleT + dt * fps * (0.85 + 0.25 * Math.sin(bot.clock * 0.37))) % cycle("idle")
        // ---- gestures while it speaks
        if (bot.where === "stand") {
            if (!bot.gesture && bot.speaking && bot.clock >= bot.nextGesture) {
                if (!bot.greeted) { bot.greeted = true; gestureNow(bot.me.hello) }
                else gestureNow(bot.me.gestures[Math.floor(Math.random() * bot.me.gestures.length)])
            }
        }
        if (bot.gesture) {
            const g = bot.gesture
            g.t += dt * fps * bot.me.pace
            const end = g.to - g.t
            const fadeIn = (g.t - g.from) / (0.35 * fps), fadeOut = end / (0.45 * fps)
            bot.gestureW = Math.max(0, Math.min(1, fadeIn, fadeOut))
            if (g.t >= g.to || bot.where !== "stand") {
                bot.gesture = null
                bot.gestureW = 0
                bot.nextGesture = bot.clock + bot.rnd(bot.me.apart[0], bot.me.apart[1])
            }
        }
        // ---- its head
        if (bot.where === "stand" && bot.clock >= bot.nextLife) {
            bot.nextLife = bot.clock + (bot.speaking ? bot.rnd(0.9, 2) : bot.rnd(2.2, 5.5))
            liveOn()
        }
        if (bot.own !== bot.none && bot.clock >= bot.ownUntil) bot.own = bot.none
        let loud = 0
        if (bot.speaking && bot.where === "stand") {
            if (bot.level >= 0) loud = bot.level
            else { bot.quiet -= dt; if (bot.quiet <= 0) { bot.quiet = bot.rnd(0.1, 0.24); bot.voiced = Math.random() < 0.25 ? 0.1 : bot.rnd(0.4, 1) } loud = bot.voiced }
        }
        if (loud > 0 || bot.loud > 0) { const l = bot.loud + (loud - bot.loud) * Math.min(1, dt * 14); bot.loud = l < 0.0005 ? 0 : l }
        const a = aim(), own = bot.own, look = bot.look, rate = bot.lookRate
        const yaw = a[0] + own.yaw, pitch = a[1] + own.pitch - bot.me.nod * bot.loud
        const roll = own.roll + (bot.loud > 0 ? bot.me.bob * 3 * bot.loud * Math.sin(bot.clock * 7) : 0)
        let ly = look.yaw, lp = look.pitch, lr = look.roll, vy = rate.yaw, vp = rate.pitch, vr = rate.roll, h = dt
        while (h > 0) {
            const st = h < 0.008 ? h : 0.008
            h -= st
            vy += (60 * (yaw - ly) - 12 * vy) * st; ly += vy * st
            vp += (60 * (pitch - lp) - 12 * vp) * st; lp += vp * st
            vr += (60 * (roll - lr) - 12 * vr) * st; lr += vr * st
        }
        look.yaw = ly; look.pitch = lp; look.roll = lr
        rate.yaw = vy; rate.pitch = vp; rate.roll = vr
        pose()
        if (bot.where !== "stand" || bot.clock < bot.settleUntil) plant(dt)
    }
    // ---------------------------------------------------------------- the foot it stands on
    // The run of the game is played at an even speed, but no stride is even, the way bends, and
    // to stop or start the run and standing are mixed: each would drag the foot it stands on
    // over the floor. So while it walks the figure is shifted, a little off its way, just as
    // far as keeps that foot where it came down; when no foot is down it eases back onto its way
    property var feet: []
    property real footFloor: 0
    /// Which foot is held, or -1, and where it came down
    property int lock: -1
    property real lockX: 0
    property real lockZ: 0
    property real offX: 0
    property real offZ: 0
    property real settleUntil: 0
    function plant(dt) {
        if (bot.feet.length === 0) return
        let i = -1, low = 1e9
        for (let k = 0; k < bot.feet.length; k++) {
            const y = bot.feet[k].scenePosition.y
            if (y < low) { low = y; i = k }
        }
        const ease = Math.exp(-dt * 1.2)
        if (low < bot.footFloor + 1.5) {
            const p = bot.feet[i].scenePosition
            if (bot.lock === i) {
                bot.offX -= p.x - bot.lockX
                bot.offZ -= p.z - bot.lockZ
                if (bot.where !== "stand") { bot.offX *= ease; bot.offZ *= ease }
                body.position = Qt.vector3d(bot.px + bot.offX, 0, bot.pz + bot.offZ)
                const q = bot.feet[i].scenePosition
                bot.lockX = q.x; bot.lockZ = q.z
            } else { bot.lock = i; bot.lockX = p.x; bot.lockZ = p.z }
        } else {
            bot.lock = -1
            const e = Math.exp(-dt * 6)
            bot.offX *= e; bot.offZ *= e
        }
    }
    /// The cycle of steps goes on by `by` (a share of one cycle); a foot that comes down says so
    function advance(by) {
        const c = bot.moves.clips.walk
        const n = cycle("walk")
        const from = bot.stepPhase * n
        bot.stepPhase = (bot.stepPhase + by) % 1
        const to = bot.stepPhase * n
        for (const f of c.lands) {
            const hit = from <= to ? (f > from && f <= to) : (f > from || f <= to)
            if (hit && bot.walkW > 0.4) bot.stepped()
        }
    }

    /// The pose of this frame onto the joints
    function pose() {
        if (!bot.ready) return
        const r = bot.rot, p = bot.pos
        sample("idle", bot.idleT, r, p)
        if (bot.walkW > 0) {
            sample("walk", bot.stepPhase * cycle("walk"), bot.mixRot, bot.mixPos)
            blend(r, p, bot.mixRot, bot.mixPos, bot.walkW)
        }
        if (bot.gesture && bot.gestureW > 0) {
            sample(bot.gesture.clip, bot.gesture.t, bot.mixRot, bot.mixPos)
            blend(r, p, bot.mixRot, bot.mixPos, bot.gestureW)
        }
        const T = bot.turns, S = bot.slides, was = bot.putRot, at = bot.putPos
        for (let j = 0; j < S.length; j++) {
            const i = j * 3
            if (!S[j] || Math.abs(p[i] - at[i]) + Math.abs(p[i + 1] - at[i + 1]) + Math.abs(p[i + 2] - at[i + 2]) < 0.004) continue
            at[i] = p[i]; at[i + 1] = p[i + 1]; at[i + 2] = p[i + 2]
            S[j].position = Qt.vector3d(p[i], p[i + 1], p[i + 2])
        }
        for (let j = 0; j < T.length; j++) {
            if (!T[j]) continue
            const i = j * 4
            const l = Math.sqrt(r[i] * r[i] + r[i + 1] * r[i + 1] + r[i + 2] * r[i + 2] + r[i + 3] * r[i + 3]) || 1
            const x = r[i] / l, y = r[i + 1] / l, z = r[i + 2] / l, w = r[i + 3] / l
            // (the squares of what the four differ by: a fortieth of a degree. The head is turned
            // further below, and put in every frame)
            const dx = x - was[i], dy = y - was[i + 1], dz = z - was[i + 2], dw = w - was[i + 3]
            if (j !== bot.headAt && dx * dx + dy * dy + dz * dz + dw * dw < 5e-8) continue
            was[i] = x; was[i + 1] = y; was[i + 2] = z; was[i + 3] = w
            if (j !== bot.headAt) T[j].rotation = Qt.quaternion(w, x, y, z)
        }
        const bx = bot.px + bot.offX, bz = bot.pz + bot.offZ
        if (body.x !== bx || body.z !== bz) body.position = Qt.vector3d(bx, 0, bz)
        if (body.eulerRotation.y !== bot.heading) body.eulerRotation = Qt.vector3d(0, bot.heading, 0)
        // What carries the eye turns about the figure's own axes: the turn is carried into the
        // frame of the joint it hangs on
        const head = bot.nodes.head
        if (head && head.parent) {
            const e = Quaternion.fromEulerAngles(-bot.look.pitch, bot.look.yaw, -bot.look.roll)
            const frame = body.sceneRotation.inverted().times(head.parent.sceneRotation)
            const i = bot.headAt * 4
            head.rotation = frame.inverted().times(e).times(frame).times(Qt.quaternion(was[i + 3], was[i], was[i + 1], was[i + 2]))
        }
    }

    // ---------------------------------------------------------------- the picture
    View3D {
        x: -bot.roomLeft
        y: -bot.roomTop
        width: bot.width + bot.roomLeft + bot.roomRight
        height: bot.height + bot.roomTop + bot.below
        visible: bot.where !== "away"
        // Only a picture: the pointer goes through it to whatever lies under it
        containmentMask: QtObject { function contains(point: point): bool { return false } }
        camera: eye
        environment: ApRoom3D {}
        // An eye far off, a little above, that sees `span` units over the height of the item
        // where the figure stands; of what lies around the item the same picture, cut wider
        FrustumCamera {
            id: eye
            readonly property real t: bot.tilt * Math.PI / 180
            readonly property real step: 2 * clipNear * (bot.span * Math.cos(t) / 2 / bot.distance) / Math.max(1, bot.height)
            position: Qt.vector3d(0, bot.aimY + bot.distance * Math.sin(t), bot.distance * Math.cos(t))
            eulerRotation.x: -bot.tilt
            clipNear: 10
            clipFar: 5000
            top: step * (bot.height / 2 + bot.roomTop)
            bottom: -step * (bot.height / 2 + bot.below)
            left: -step * (bot.width / 2 + bot.roomLeft)
            right: step * (bot.width / 2 + bot.roomRight)
        }
        DirectionalLight { eulerRotation: Qt.vector3d(-38, -32, 0); brightness: 1.35 }
        DirectionalLight { eulerRotation: Qt.vector3d(12, 145, 0); brightness: 0.45 }
        Node {
            id: body
            Loader3D {
                id: figure
                source: bot.model
                active: bot.model.toString() !== ""
                onLoaded: bot.bind()
            }
        }
    }
}
