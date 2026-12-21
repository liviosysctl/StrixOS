// The test chamber of the building (ApScene3D), where the portals show what the lab is waiting
// for. An employee stands in it with the portal gun; when something loads (ApStage.load) they
// shoot the portals of its scene, and an object Livio supplied comes through them, one scene for
// every kind of wait. Things move as things do: they fall, fly out of a portal as fast as they
// went into the other one, land, slide and come to rest; what is half through a portal is cut at
// its surface. Nothing appears or vanishes: it comes out of a portal and leaves through one. A
// portal whose partner is shut leads somewhere else, out of the building.
//
//   kind      the wait                         the scene
//   start     an app or a service starts;      the swivel chair falls for ever: down through
//             any long wait, and every wait    blue, up out of orange, back down into it and up
//             that says nothing of its kind    out of blue again, turning slowly
//   push      git push                         commits: two storage cubes drop through blue
//                                              in the floor, slide out of orange at the foot of
//                                              the wall, across the floor and down blue again
//   pull      git pull, fetch, clone           the same the other way: down orange, out of blue
//   deploy    a deploy, a release              the companion cube is pushed out of orange in the
//                                              wall one step at a time, waiting at each, falls
//                                              to the floor; orange shuts, and blue, shot under
//                                              it, takes it out of the building
//   snapshot  a snapshot                       a storage cube slides out of orange, and a copy
//                                              of it right behind; both leave through blue
//   backup    an offsite backup                the companion cube leaves through blue and arcs
//                                              high into orange, again and again
//   restore   a restore                        the same the other way, out of orange into blue
//   sync      a database sync, replication     two storage cubes go round and round between
//                                              blue and orange in the floor, one after the other
//   health    a health check                   the defective turret is flung up out of orange,
//                                              lands on its feet, looks about and opens its
//                                              wings for a moment, finds all well (it would not
//                                              see otherwise); blue takes it away
//   login     a login, a key, an unlock        PotatOS comes through, and the round door of the
//                                              chamber opens while it is there
//   search    a search, a query, a scan        the radio, searching: it goes down blue, out of
//                                              orange, over the floor and down again
//   connect   a connection, a tunnel           the radio as the first packet: blue, orange, and
//                                              it arcs across, slowly
//   bots      the staff talking                PotatOS hops across and back, a portal shot under
//                                              it each time: a message, and the reply
//   build     a build                          the parts come out of orange: a storage cube, the
//                                              radio and PotatOS; blue, shot under each, takes
//                                              them; then the cake comes out of orange, the
//                                              finished build, and when the build is done, blue
//                                              takes it (the cake is a lie)
// A machine that restarts has its own scene at its own cabinet (ApScene3D).
//
// The chamber's units are sides of a machine, from its back left corner on the floor: x along
// the house (u), z towards the front (v), y up.
import QtQuick
import QtQuick3D
import Quickshell.Io

Node {
    id: chamber

    /// Units of the scene for one side of a machine
    property real s: 100
    /// Its width and depth, and the height of its walls
    property real w: 3.6
    property real d: 2.4
    property real wallH: 1.7
    /// Where the props are (ApPropModel3D), and the employees' figure (ApPerson3D)
    property string props: ""
    property string human: ""
    /// The view's turn, for the employee's plate
    property real toCamera: 45
    property vector3d facing: Qt.vector3d(-35.264, 45, 0)
    /// Moves only while the slide is up
    property bool live: true
    /// The scene that is wanted now, or "": a scene that runs finishes its round and leaves the
    /// chamber empty when it is no longer wanted
    property string kind: ""
    /// The scene that plays, while it plays
    property string playing: ""
    readonly property bool busy: playing !== ""
    /// Something is heard: shoot (a shot of the gun), open and close (a portal)
    signal sounded(string name)
    /// A motor runs (the round door): never played here, only told
    signal moved(string kind, real size)

    /// The scenes this knows, and which one a kind of wait gets
    readonly property var kinds: ["start", "push", "pull", "deploy", "snapshot", "backup", "restore", "sync", "health", "login", "search", "connect", "bots", "build"]

    // ------------------------------------------------------------------ Geometry
    readonly property real metre: 0.6
    /// Gravity, in sides of a machine a second squared (a metre is 0.6 of them)
    readonly property real g: 6
    /// The portals' height
    readonly property real portalH: 1.2
    function v3(a) { return Qt.vector3d(a[0] * s, a[1] * s, a[2] * s) }
    function add(a, b) { return [a[0] + b[0], a[1] + b[1], a[2] + b[2]] }
    function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]] }
    function mul(a, k) { return [a[0] * k, a[1] * k, a[2] * k] }
    function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
    // Quaternions as [w, x, y, z]
    function qm(a, b) {
        return [a[0] * b[0] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3], a[0] * b[1] + a[1] * b[0] + a[2] * b[3] - a[3] * b[2],
            a[0] * b[2] - a[1] * b[3] + a[2] * b[0] + a[3] * b[1], a[0] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[0]]
    }
    function qc(q) { return [q[0], -q[1], -q[2], -q[3]] }
    function qr(q, v) { const p = qm(qm(q, [0, v[0], v[1], v[2]]), qc(q)); return [p[1], p[2], p[3]] }
    function qa(axis, deg) { const h = deg * Math.PI / 360, k = Math.sin(h); return [Math.cos(h), axis[0] * k, axis[1] * k, axis[2] * k] }
    function qn(q) { const l = Math.hypot(q[0], q[1], q[2], q[3]); return [q[0] / l, q[1] / l, q[2] / l, q[3] / l] }
    function qslerp(a, b, t) {
        let c = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
        if (c < 0) { b = b.map(x => -x); c = -c }
        if (c > 0.9995) return qn(a.map((x, i) => x + (b[i] - x) * t))
        const th = Math.acos(c), sn = Math.sin(th)
        return a.map((x, i) => (x * Math.sin((1 - t) * th) + b[i] * Math.sin(t * th)) / sn)
    }
    readonly property var up: [0, 1, 0]
    /// The places where portals open: at the foot of the back wall, higher in it, and two in the
    /// floor (the second turned round, so that what arcs out of the first comes down into it)
    readonly property var slots: {
        const floor = qa([1, 0, 0], -90)
        const out = {
            low: { o: [1.2, portalH / 2 + 0.03, 0], q: [1, 0, 0, 0] },
            high: { o: [2.45, 0.8, 0], q: [1, 0, 0, 0] },
            one: { o: [1.2, 0, 1.5], q: floor },
            two: { o: [2.5, 0, 1.5], q: floor },
            turned: { o: [2.5, 0, 1.5], q: qm(qa([0, 1, 0], 180), floor) }
        }
        for (const k in out) {
            const p = out[k]
            p.name = k
            p.n = qr(p.q, [0, 0, 1]); p.ex = qr(p.q, [1, 0, 0]); p.ey = qr(p.q, [0, 1, 0])
            p.floor = p.n[1] > 0.9
            p.home = p.o.slice()
        }
        return out
    }
    readonly property var slotNames: ["low", "high", "one", "two", "turned"]
    /// Where the employee stands, and where the round door is (in the left wall)
    readonly property var post: [3.25, 1.0]
    readonly property real doorZ: 1.2

    // ------------------------------------------------------------------ What the props are
    FileView { id: list; path: chamber.props === "" ? "" : chamber.props.replace(/^file:\/\//, "") + "props.json"; blockLoading: true; printErrors: false }
    readonly property var sizes: {
        const out = {}
        try { for (const p of JSON.parse(list.text())) out[p.name] = [p.size.x, p.size.y, p.size.z] } catch (e) {}
        return out
    }
    /// Some props came larger than the thing is: the radio and the cake are brought to a
    /// size they have (a radio about 0.4 m high, a cake about 0.4 m across)
    readonly property var fits: ({ radio: 0.5, cake: 0.45 })
    function fit(name) { return fits[name] || 1 }
    /// Half its sides in units of the chamber
    function half(name) { const z = sizes[name] || [0.6, 0.6, 0.6], k = metre * fit(name) / 2; return [z[0] * k, z[1] * k, z[2] * k] }

    // ------------------------------------------------------------------ The portals
    /// Which are open and in which colour: { slot: { open, orange } }
    property var gates: ({})
    function gate(name) { return gates[name] || { open: false, orange: false } }
    function setGate(name, open, orange) {
        const g = Object.assign({}, gates)
        g[name] = { open: open, orange: orange === undefined ? gate(name).orange : orange }
        gates = g
    }
    /// A portal is there for what passes once it is all open
    function ready(name) { const p = portals[name]; return !!p && p.open && p.shown > 0.97 }
    /// The open portal of the other colour, or null
    function partner(name) {
        const o = gate(name).orange
        for (const k of slotNames) if (k !== name && ready(k) && gate(k).orange !== o) return k
        return null
    }
    property var portals: ({})
    Repeater3D {
        model: chamber.slotNames
        ApPortal3D {
            id: opening
            required property string modelData
            readonly property var slot: chamber.slots[modelData]
            position: chamber.v3(slot.home)
            rotation: Qt.quaternion(slot.q[0], slot.q[1], slot.q[2], slot.q[3])
            size: chamber.portalH * chamber.s
            open: chamber.gate(modelData).open
            orange: chamber.gate(modelData).orange
            Component.onCompleted: { const p = Object.assign({}, chamber.portals); p[modelData] = opening; chamber.portals = p }
            onOpened: chamber.sounded("open")
            onClosed: chamber.sounded("close")
        }
    }

    // ------------------------------------------------------------------ The bodies
    /// What moves: { name, half, p, v, q, w, upright, rests, drive, act, gone, into, born }
    property var bodies: []
    /// How far a body reaches from its middle along a direction
    function reach(b, dir) { const l = qr(qc(b.q), dir); return Math.abs(l[0]) * b.half[0] + Math.abs(l[1]) * b.half[1] + Math.abs(l[2]) * b.half[2] }
    function local(slot, p) { const r = sub(p, slot.o); return [dot(r, slot.ex), dot(r, slot.ey), dot(r, slot.n)] }
    function inside(slot, p, margin) {
        const l = local(slot, p), a = portalH * 32 / 112 - (margin || 0), bb = portalH / 2 - (margin || 0)
        return (l[0] * l[0]) / (a * a) + (l[1] * l[1]) / (bb * bb) < 1
    }
    /// Where what is at p with turn q in front of (or behind) portal x is at portal y
    function through(x, y, p, v, q, w) {
        const X = slots[x], Y = slots[y]
        const m = qm(qm(Y.q, [0, 0, 1, 0]), qc(X.q))
        return { p: add(Y.o, qr(m, sub(p, X.o))), v: v ? qr(m, v) : null, q: qn(qm(m, q)), w: w ? qr(m, w) : null }
    }
    /// A body, coming out of `from` (behind it, as far as it reaches, moving out at `speed`), or
    /// standing at `at`
    function spawn(spec) {
        const b = { name: spec.name, half: half(spec.name), v: [0, 0, 0], w: spec.spin || [0, 0, 0], q: spec.q || [1, 0, 0, 0],
            upright: spec.upright !== false, rests: false, drive: spec.drive || null, act: spec.act || null, gone: false, into: null,
            born: clock, last: {}, tag: spec.tag || "", slot: -1, slide: spec.slide || 1.6 }
        if (spec.from) {
            const X = slots[spec.from]
            const depth = reach(b, X.n) + 0.02
            const o = add(X.o, spec.offset || [0, 0, 0])
            b.p = add(o, mul(X.n, -depth))
            b.v = add(mul(X.n, spec.speed || 0), spec.drift || [0, 0, 0])
            // Sent into a portal of the floor: as much sideways as it takes to come down in its
            // middle on each flight after this first one (which is a little longer: it starts
            // below the floor)
            if (spec.to) {
                const T = slots[spec.to], sp = spec.speed || 1
                const tt = 2 * Math.sqrt(Math.max(0, sp * sp - 2 * g * depth)) / g
                b.v[0] = (T.o[0] - o[0]) / tt
                b.v[2] = (T.o[2] - o[2]) / tt
            }
            // Aimed at a place of the floor: as much sideways as it takes to fly there and slide
            // to a stop on it (v t + v² / 2a = the way)
            if (spec.aim) {
                const tt = 2 * (spec.speed || 0) / g, a = 1.6
                const dx = spec.aim[0] - o[0], dz = spec.aim[1] - o[2], way = Math.hypot(dx, dz)
                const v = way > 0 ? a * (-tt + Math.sqrt(tt * tt + 2 * way / a)) : 0
                b.v[0] = way > 0 ? dx / way * v : 0
                b.v[2] = way > 0 ? dz / way * v : 0
            }
        } else b.p = spec.at.slice()
        // Two of the six props are its own: where it is, and where it is half through
        for (let i = 0; i < 3; i++) if (!bodies.some(o => o.slot === i)) { b.slot = i; break }
        bodies = bodies.concat([b])
        return b
    }
    /// Where the body will go in next, by running it on for a while; null if into none
    function next(b) {
        const c = { half: b.half, p: b.p.slice(), v: b.v.slice(), q: b.q.slice(), w: b.w.slice(), upright: b.upright, slide: b.slide, last: Object.assign({}, b.last), drive: null, gone: false, into: null }
        for (let i = 0; i < 4 * 120; i++) {
            const hit = step(c, 1 / 120, true)
            if (hit) return hit
        }
        return null
    }
    /// One step of a body; with `probe` it only says which portal it went into
    function step(b, dt, probe) {
        if (b.gone) return null
        if (b.drive && !probe) {
            const t = clock - b.born
            const r = b.drive(t, b)
            if (r === null) b.drive = null
            else { if (r.p) b.p = r.p; if (r.q) b.q = r.q; b.v = r.v || [0, 0, 0]; return null }
        }
        b.v = add(b.v, [0, -g * dt, 0])
        b.p = add(b.p, mul(b.v, dt))
        const wl = Math.hypot(b.w[0], b.w[1], b.w[2])
        if (wl > 1e-6) b.q = qn(qm(qa(mul(b.w, 1 / wl), wl * dt * 180 / Math.PI), b.q))
        // Through a portal: its middle passes the plane inside the oval
        for (const k of slotNames) {
            const X = slots[k]
            const dd = dot(sub(b.p, X.o), X.n)
            const was = b.last[k]
            b.last[k] = dd
            if (b.into === k) {
                if (dd < -reach(b, X.n) - 0.02) { b.gone = true; return probe ? k : null }
                continue
            }
            if (was === undefined || !(was > 0 && dd <= 0) || !ready(k) || !inside(X, b.p, 0)) continue
            if (probe) return k
            const y = partner(k)
            if (y === null) { b.into = k; continue }
            const t = through(k, y, b.p, b.v, b.q, b.w)
            b.p = t.p; b.v = t.v; b.q = t.q; b.w = t.w
            b.last = {}
            b.last[y] = dot(sub(b.p, slots[y].o), slots[y].n)
            break
        }
        // The walls (and the open front, as though there were glass): what is in the room stays
        // in it, but for the back wall where a portal in it is open and it is going through
        if (b.into === null && b.p[1] > 0) {
            const rx = reach(b, [1, 0, 0]), rz = reach(b, [0, 0, 1])
            if (b.p[0] < rx && b.v[0] < 0) { b.p[0] = rx; b.v[0] *= -0.3 }
            if (b.p[0] > w - rx && b.v[0] > 0) { b.p[0] = w - rx; b.v[0] *= -0.3 }
            if (b.p[2] > d - rz && b.v[2] > 0) { b.p[2] = d - rz; b.v[2] *= -0.3 }
            const through = slotNames.some(k => !slots[k].floor && ready(k) && inside(slots[k], b.p, 0))
            if (!through && b.p[2] > 0 && b.p[2] < rz && b.v[2] < 0) { b.p[2] = rz; b.v[2] *= -0.3 }
        }
        // The floor, but where it is open
        if (b.into === null && b.p[1] > -0.05) {
            let hole = false
            for (const k of slotNames) if (slots[k].floor && ready(k) && inside(slots[k], b.p, 0.04)) hole = true
            const low = b.p[1] - reach(b, up)
            // Touching it: on it, or within a hair of it (what turns as it lies lifts a little)
            if (!hole && low < 0.006 && b.v[1] <= 0.05) {
                if (low < 0) b.p[1] -= low
                b.v[1] = b.v[1] < -0.9 ? -b.v[1] * 0.16 : 0
                // It slides to a stop and settles on its feet (or on its nearest face)
                const sp = Math.hypot(b.v[0], b.v[2]), stop = (b.slide || 1.6) * dt
                const k2 = sp > stop ? (sp - stop) / sp : 0
                b.v[0] *= k2; b.v[2] *= k2
                b.w = mul(b.w, Math.max(0, 1 - 9 * dt))
                b.q = qslerp(b.q, rest(b), Math.min(1, 9 * dt))
            }
        }
        // At rest: hardly moved for a quarter of a second
        if (!probe) {
            const was = b.was || b.p
            b.quiet = Math.hypot(b.p[0] - was[0], b.p[1] - was[1], b.p[2] - was[2]) < 0.1 * dt && b.into === null ? (b.quiet || 0) + dt : 0
            b.was = b.p.slice()
            b.rests = b.quiet > 0.25
        }
        return null
    }
    /// How it lies when it has come to rest: upright, turned only about the vertical, or on the
    /// face nearest to the floor
    function rest(b) {
        let axis = [0, 1, 0]
        if (!b.upright) {
            let best = -2
            for (const a of [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]) {
                const wv = qr(b.q, a)
                if (wv[1] > best) { best = wv[1]; axis = a }
            }
        }
        const now = qr(b.q, axis)
        const c = Math.max(-1, Math.min(1, now[1]))
        const ax = [-now[2], 0, now[0]], l = Math.hypot(ax[0], ax[2])
        // Upside down, or nearly so, the way over is not clear: it goes over sideways
        if (l < 0.05) return c > 0 ? b.q : qn(qm(qa([1, 0, 0], Math.acos(c) * 180 / Math.PI), b.q))
        return qn(qm(qa([ax[0] / l, 0, ax[2] / l], Math.acos(c) * 180 / Math.PI), b.q))
    }

    // ------------------------------------------------------------------ Time
    /// Seconds since the chamber began to play
    property real clock: 0
    property real spare: 0
    FrameAnimation {
        running: chamber.live && (chamber.busy || chamber.bodies.length > 0 || chamber.script.length > 0)
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            chamber.spare += dt
            const h = 1 / 240
            while (chamber.spare >= h) {
                chamber.spare -= h
                chamber.clock += h
                for (const b of chamber.bodies) chamber.step(b, h, false)
            }
            chamber.bodies = chamber.bodies.filter(b => !b.gone)
            chamber.advance()
            chamber.draw()
        }
    }

    // ------------------------------------------------------------------ The script of a scene
    /// The steps still to do: { shoot, orange } { close } { wait } { until } { spawn } { call }
    property var script: []
    property real waitUntil: 0
    property bool waitingShot: false
    function advance() {
        while (script.length > 0) {
            if (waitingShot) return
            const s = script[0]
            if (s.wait !== undefined) {
                if (waitUntil === 0) waitUntil = clock + s.wait
                if (clock < waitUntil) return
                waitUntil = 0
            } else if (s.until) {
                if (!s.until()) return
            } else if (s.shoot) {
                // The next step waits until the portal it opens is all open
                waitingShot = true
                shoot(s.shoot, !!s.orange)
                const slot = s.shoot
                script = [{ until: () => ready(slot) }].concat(script.slice(1))
                continue
            } else if (s.close) setGate(s.close, false)
            else if (s.spawn) spawn(s.spawn)
            else if (s.call) {
                // A call may give the steps that follow instead
                const then = s.call()
                if (Array.isArray(then)) { script = then; continue }
            }
            script = script.slice(1)
        }
        if (playing !== "") nextRound()
    }
    /// Starts a scene, or goes on with the one that plays
    onKindChanged: if (kind !== "" && playing === "" && live) begin()
    onLiveChanged: if (live && kind !== "" && playing === "") begin()
    function begin() {
        for (const k of slotNames) slots[k].o = slots[k].home.slice()
        const name = kinds.indexOf(kind) >= 0 ? kind : "start"
        playing = name
        round = 0
        script = scenes[name].intro || []
    }
    property int round: 0
    function nextRound() {
        const sc = scenes[playing]
        if (round > 0 && kind !== playing) {
            // Not wanted any more: what loops is let out, then the chamber is empty
            if (sc.loops && !drained) { script = drain(); drained = true; return }
            // A portal a round left open shuts
            if (!drained && slotNames.some(k => gate(k).open)) {
                script = [{ call: () => { for (const k of slotNames) if (gate(k).open) setGate(k, false) } }, { wait: 0.5 }]
                drained = true
                return
            }
            drained = false
            playing = ""
            if (kind !== "") Qt.callLater(begin)
            return
        }
        round += 1
        script = sc.round ? sc.round(round) : [{ until: () => kind !== playing }]
    }
    property bool drained: false
    /// Lets out what goes round and round: when nothing is half through a portal, all but the
    /// one most of it is on its way into shut; what goes in then is gone, and that portal shuts
    /// as well. What comes to rest on the floor goes down a portal shot under it.
    function drain() {
        let into = null, lying = null
        return [
            { until: () => {
                lying = bodies.find(b => b.rests && b.slot >= 0) || null
                if (lying || bodies.length === 0) return true
                const crossing = bodies.some(b => slotNames.some(k => ready(k) && Math.abs(dot(sub(b.p, slots[k].o), slots[k].n)) < reach(b, slots[k].n) - 0.01 && inside(slots[k], b.p, -0.3)))
                if (crossing) return false
                const count = {}
                into = null
                for (const k of bodies.map(b => next(b))) if (k !== null) { count[k] = (count[k] || 0) + 1; if (into === null || count[k] > count[into]) into = k }
                return true
            } },
            { call: () => {
                if (lying) {
                    const b = lying
                    for (const k of slotNames) if (gate(k).open) setGate(k, false)
                    return [{ wait: 0.5 }].concat(under(b, "one", false), [{ until: () => bodies.indexOf(b) < 0 }], drain())
                }
                for (const k of slotNames) if (k !== into && gate(k).open) setGate(k, false)
            } },
            { until: () => bodies.length === 0 || bodies.some(b => b.rests) },
            { call: () => bodies.length > 0 ? drain() : undefined },
            { wait: 0.3 },
            { call: () => { for (const k of slotNames) if (gate(k).open) setGate(k, false) } },
            { wait: 0.5 }
        ]
    }

    // ------------------------------------------------------------------ The scenes
    /// Parts of the scenes. A storage cube drops in a portal shot under it as it lies
    function under(b, slot, orange) {
        // (all of the portal on the floor: what lies by a wall falls in near its end)
        const a = portalH * 32 / 112 + 0.05, l = portalH / 2 + 0.05
        return [{ call: () => { const s = slots[slot]; s.o = [Math.max(a, Math.min(w - a, b.p[0])), 0, Math.max(l, Math.min(d - l, b.p[2]))] } }, { shoot: slot, orange: orange }]
    }
    /// Each of what lies about, one after the other, down a portal shot under it; then the
    /// steps that follow
    function downEach(tags, then) {
        return [{ call: () => {
            const b = tags.map(find).find(x => x !== null)
            if (!b) return then
            return under(b, "one", false).concat([{ until: () => bodies.indexOf(b) < 0 }, { close: "one" }, { wait: 0.45 }], downEach(tags, then))
        } }]
    }
    function find(tag) { return bodies.find(b => b.tag === tag) || null }
    function still(tag) { const b = find(tag); return !b || b.rests }
    function goneAll() { return bodies.length === 0 }
    /// The defective turret's look about: [yaw, pitch, wings] over the seconds it stands
    function lookAbout(t) {
        const k = Math.max(0, Math.min(1, (t - 0.3) / 0.4))
        const yaw = k * 42 * Math.sin((t - 0.3) * 1.9)
        const wings = t > 2.6 && t < 3.9 ? Math.min(1, (t - 2.6) / 0.25, (3.9 - t) / 0.3) : 0
        return { yaw: yaw, pitch: 8 * Math.sin(t * 1.3) * k, wingL: -0.1 * wings, wingR: 0.1 * wings }
    }
    /// The door: open while `doorOpen`
    property bool doorOpen: false
    property real doorShown: 0
    // The door is heavy: it moves on the curve of the hydraulics
    Behavior on doorShown { NumberAnimation { duration: 900; easing.type: Easing.BezierSpline; easing.bezierCurve: ApStyle.lowering } }
    onDoorOpenChanged: { doorShown = doorOpen ? 1 : 0; moved("door", 1) }

    readonly property var scenes: ({
        start: {
            loops: true,
            intro: [{ shoot: "two", orange: true }, { wait: 0.15 },
                { spawn: { name: "swivelChair", from: "two", speed: 4.2, q: qa([1, 0, 0], 180), spin: [0, 0.7, 0], tag: "chair" } },
                { shoot: "one", orange: false }]
        },
        sync: {
            loops: true,
            intro: [{ shoot: "one", orange: false }, { shoot: "two", orange: true }, { wait: 0.1 },
                { spawn: { name: "storageCube", from: "two", speed: 3.5, spin: [0.4, 0.3, 0], upright: false } },
                { wait: 0.38 },
                { spawn: { name: "storageCube", from: "two", speed: 3.5, spin: [-0.3, 0.4, 0], upright: false } }]
        },
        push: {
            loops: true,
            intro: [{ shoot: "low", orange: true }, { wait: 0.1 },
                { spawn: { name: "storageCube", from: "low", speed: 1.9, upright: false, slide: 0.8 } },
                { shoot: "one", orange: false },
                { wait: 1.0 }, { spawn: { name: "storageCube", from: "low", speed: 1.9, upright: false, slide: 0.8 } }]
        },
        pull: {
            loops: true,
            intro: [{ shoot: "low", orange: false }, { wait: 0.1 },
                { spawn: { name: "storageCube", from: "low", speed: 1.9, upright: false, slide: 0.8 } },
                { shoot: "one", orange: true },
                { wait: 1.0 }, { spawn: { name: "storageCube", from: "low", speed: 1.9, upright: false, slide: 0.8 } }]
        },
        search: {
            loops: true,
            intro: [{ shoot: "low", orange: true }, { wait: 0.1 },
                { spawn: { name: "radio", from: "low", speed: 1.9, slide: 0.8 } },
                { shoot: "one", orange: false },
                { wait: 1.3 }, { spawn: { name: "radio", from: "low", speed: 1.9, slide: 0.8 } }]
        },
        backup: {
            loops: true,
            intro: [{ shoot: "turned", orange: true }, { shoot: "one", orange: false }, { wait: 0.15 },
                { spawn: { name: "companionCube", from: "one", speed: 4.1, to: "turned", spin: [0, 0, -1.3], upright: false } }]
        },
        restore: {
            loops: true,
            intro: [{ shoot: "turned", orange: false }, { shoot: "one", orange: true }, { wait: 0.15 },
                { spawn: { name: "companionCube", from: "one", speed: 4.1, to: "turned", spin: [0, 0, -1.3], upright: false } }]
        },
        connect: {
            loops: true,
            intro: [{ shoot: "one", orange: false }, { shoot: "turned", orange: true }, { wait: 0.4 },
                { spawn: { name: "radio", from: "one", speed: 3.6, to: "turned", spin: [0, 0.9, 0] } }]
        },
        deploy: {
            // One cube at a time, pushed out in three steps from the other side
            round: n => [
                { shoot: "high", orange: true }, { wait: 0.2 },
                { spawn: { name: "companionCube", from: "high", tag: "cube", upright: false, drive: (t, b) => {
                    const X = slots.high, r = reach(b, X.n) + 0.02
                    // Three pushes of 0.35 s, each a third of the way, 0.55 s apart
                    let k = 0
                    for (let i = 0; i < 3; i++) { const u = Math.max(0, Math.min(1, (t - i * 0.9) / 0.35)); k += (1 - Math.pow(1 - u, 3)) / 3 }
                    if (t > 2.15) return null
                    return { p: add(X.o, mul(X.n, -r + k * 2 * r)) }
                } } },
                { wait: 2.4 }, { until: () => still("cube") }, { close: "high" }, { wait: 0.5 }
            ].concat(under({ get p() { return find("cube").p } }, "one", false), [{ until: goneAll }, { close: "one" }, { wait: 0.8 }])
        },
        snapshot: {
            round: n => [
                { shoot: "low", orange: true }, { wait: 0.2 },
                { spawn: { name: "storageCube", from: "low", speed: 2.0, tag: "a", upright: false } }, { wait: 0.75 },
                { spawn: { name: "storageCube", from: "low", speed: 1.2, tag: "b", upright: false } },
                { wait: 1.0 }, { until: () => still("a") && still("b") }, { close: "low" }, { wait: 0.6 }
            ].concat(downEach(["a", "b"], [{ wait: 0.4 }]))
        },
        health: {
            round: n => [
                { shoot: "two", orange: true }, { wait: 0.2 },
                { spawn: { name: "defectiveTurret", from: "two", speed: 3.2, q: qa([1, 0, 0], 180), spin: [2.9, 0, 0], tag: "turret" } },
                { wait: 0.4 }, { close: "two" }, { wait: 0.6 }, { until: () => still("turret") },
                { call: () => { const b = find("turret"); if (b) b.act = lookAbout; b.actFrom = clock } }, { wait: 4.4 },
                { call: () => { const b = find("turret"); if (b) b.act = null } }
            ].concat(under({ get p() { return find("turret").p } }, "one", false), [{ until: goneAll }, { close: "one" }, { wait: 0.8 }])
        },
        login: {
            round: n => [
                { shoot: "high", orange: true }, { wait: 0.2 },
                { spawn: { name: "potatos", from: "high", speed: 1.4, tag: "key", spin: [0, 0, 0] } },
                { wait: 0.6 }, { close: "high" }, { until: () => still("key") },
                { call: () => doorOpen = true }, { wait: 2.6 }
            ].concat(under({ get p() { return find("key").p } }, "one", false),
                [{ until: goneAll }, { close: "one" }, { call: () => doorOpen = false }, { wait: 1.2 }])
        },
        bots: {
            round: n => {
                // Across: out of one portal, high over, and down where the other is shot under it
                const from = n % 2 ? "one" : "two", to = n % 2 ? "two" : "one", dir = n % 2 ? 1 : -1, orange = n % 2 === 0
                return [
                    n === 1 ? { shoot: from, orange: orange } : { wait: 0 }, { wait: 0.2 },
                    { spawn: { name: "potatos", from: from, speed: 3.2, aim: [slots[to].home[0], slots[to].home[2]], spin: [0, 0, -dir * 3.0], tag: "msg" } },
                    { wait: 0.5 }, { close: from }, { until: () => still("msg") }, { wait: 0.3 }
                ].concat(under({ get p() { return find("msg").p } }, to, !orange), [{ until: goneAll }, { wait: 0.6 }])
            }
        },
        build: {
            // The parts go in: a cube, a radio and a potato come out of orange, which shuts, and
            // blue, shot under each in turn, takes them; then out of orange comes what they made
            round: n => [
                { shoot: "high", orange: true }, { wait: 0.15 },
                { spawn: { name: "storageCube", from: "high", speed: 1.5, offset: [-0.12, -0.1, 0], drift: [-0.6, 0, 0], upright: false, tag: "p1" } }, { wait: 0.5 },
                { spawn: { name: "radio", from: "high", speed: 1.0, drift: [0, 0, 0], tag: "p2" } }, { wait: 0.5 },
                { spawn: { name: "potatos", from: "high", speed: 1.6, offset: [0.15, 0, 0], drift: [0.3, 0, 0], tag: "p3" } },
                { wait: 0.4 }, { close: "high" }, { wait: 0.4 }, { until: () => still("p1") && still("p2") && still("p3") }
            ].concat(downEach(["p1", "p2", "p3"], [
                { shoot: "high", orange: true }, { wait: 0.2 },
                { spawn: { name: "cake", from: "high", speed: 1.1, tag: "cake" } }, { wait: 0.7 }, { close: "high" },
                { until: () => still("cake") }, { until: () => kind !== "build" }].concat(
                downEach(["cake"], [{ wait: 0.6 }]))))
        }
    })

    // ------------------------------------------------------------------ The employee and the gun
    /// Shoots a portal: turns to it, raises the gun, fires; the portal opens where the shot hits
    function shoot(slot, orange) {
        const X = slots[slot]
        if (portals[slot]) portals[slot].position = v3(X.o)
        const at = X.o
        const dx = at[0] - post[0], dz = at[2] - post[1]
        const dist = Math.hypot(dx, dz)
        const shoulder = 0.706
        const arm = 90 + Math.atan2(at[1] - shoulder, dist) * 180 / Math.PI
        tester.stop()
        tester.run([{ side: [at[0] * s, at[2] * s] }, { pose: { armRight: arm, armLeft: arm * 0.75, head: 0 }, ms: 240, ease: "out" }, { hold: 90 },
            { call: () => fire(slot, orange) }, { hold: 700 }, { call: () => lowerSoon.restart() }])
    }
    Timer { id: lowerSoon; interval: 1200; onTriggered: if (!chamber.waitingShot) tester.run([{ pose: { armRight: 28, armLeft: 18 }, ms: 420 }, { turn: chamber.toCamera - 20 }]) }
    function fire(slot, orange) {
        sounded("shoot")
        kick.restart()
        const from = muzzle()
        const to = slots[slot].o
        streak.from = from
        streak.to = to
        streak.orange = orange
        streak.t = 0
        flying.duration = Math.max(90, Math.hypot(to[0] - from[0], to[1] - from[1], to[2] - from[2]) * 70)
        flying.slot = slot
        flying.restart()
    }
    /// The end of the gun, in the chamber's units
    function muzzle() {
        if (!gun.ready) return [post[0], 0.75, post[1]]
        const p = chamber.mapPositionFromScene(gun.mapPositionToScene(Qt.vector3d(0, 0.1, 0.22)))
        return [p.x / s, p.y / s, p.z / s]
    }
    ApPerson3D {
        id: tester
        model: chamber.human
        tall: 1.15 * chamber.s
        live: chamber.live
        toCamera: chamber.toCamera
        facing: chamber.facing
        held: gun
        Component.onCompleted: {
            position = Qt.vector3d(chamber.post[0] * chamber.s, 0, chamber.post[1] * chamber.s)
            heading = chamber.toCamera - 20
            armRight = 28
            armLeft = 18
        }
    }
    // The gun in the employee's right hand, along the arm, its top up: in the units of the arm
    // (the figure's own, 4.137 of them from its feet to its head)
    ApPropModel3D {
        id: gun
        dir: chamber.props
        name: "portalGun"
        active: chamber.props !== "" && chamber.human !== ""
        visible: parent !== chamber
        readonly property real unit: tester.tall / tester.high
        metre: chamber.metre * chamber.s / unit
        position: Qt.vector3d(0, -1.28, 0)
        rotation: Qt.quaternion(0.5, 0.5, 0.5, -0.5)
        property real claws: 0
        pose: ({ clawTop: 22 * claws, clawLeft: 22 * claws, clawRight: 22 * claws, clawTopTip: 16 * claws, clawLeftTip: 16 * claws, clawRightTip: 16 * claws })
        SequentialAnimation {
            id: kick
            NumberAnimation { target: gun; property: "claws"; to: 1; duration: 70; easing.type: Easing.OutCubic }
            NumberAnimation { target: gun; property: "claws"; to: 0; duration: 380; easing.type: Easing.InOutCubic }
        }
    }
    // The shot: a short bright streak in the portal's colour from the gun to where it hits
    Model {
        id: streak
        property var from: [0, 0, 0]
        property var to: [0, 0, 0]
        property bool orange: false
        property real t: 0
        readonly property real len: 0.42
        readonly property var dir: { const d = chamber.sub(to, from), l = Math.max(1e-4, Math.hypot(d[0], d[1], d[2])); return [d[0] / l, d[1] / l, d[2] / l, l] }
        readonly property var head: chamber.add(from, chamber.mul(dir, dir[3] * t))
        readonly property real shown: Math.min(len, dir[3] * t)
        visible: flying.running
        source: "#Cylinder"
        castsShadows: false
        receivesShadows: false
        position: chamber.v3(chamber.add(head, chamber.mul(dir, -shown / 2)))
        rotation: {
            // The cylinder stands along y: turned onto the way of the shot
            const d = dir, ax = [d[2], 0, -d[0]], l = Math.hypot(ax[0], ax[2])
            const q = l < 1e-6 ? [1, 0, 0, 0] : chamber.qa([ax[0] / l, 0, ax[2] / l], Math.acos(Math.max(-1, Math.min(1, d[1]))) * 180 / Math.PI)
            return Qt.quaternion(q[0], q[1], q[2], q[3])
        }
        scale: Qt.vector3d(0.035, Math.max(0.001, shown), 0.035)
        materials: PrincipledMaterial {
            lighting: PrincipledMaterial.NoLighting
            baseColor: Qt.tint(streak.orange ? ApStyle.eye("pbody") : ApStyle.eye("atlas"), Qt.rgba(1, 1, 1, 0.35))
        }
    }
    NumberAnimation {
        id: flying
        property string slot: ""
        target: streak; property: "t"; from: 0; to: 1
        onFinished: {
            chamber.setGate(slot, true, streak.orange)
            chamber.waitingShot = false
        }
    }

    // ------------------------------------------------------------------ What is drawn of the bodies
    // Every body where it is, and where it is half through a portal, once more at the other
    // side: six props at most, loaded when a scene needs them and kept for the next
    property var looks: []
    function draw() {
        const out = [null, null, null, null, null, null]
        for (const b of bodies) {
            if (b.slot < 0) continue
            out[2 * b.slot] = { name: b.name, p: b.p, q: b.q, half: b.half, act: b.act ? b.act(clock - (b.actFrom || 0)) : null }
            for (const k of slotNames) {
                if (!ready(k)) continue
                const X = slots[k], dd = dot(sub(b.p, X.o), X.n)
                if (Math.abs(dd) > reach(b, X.n) + 0.02 || !inside(X, b.p, 0)) continue
                const y = partner(k)
                if (y === null) continue
                const t = through(k, y, b.p, null, b.q, null)
                out[2 * b.slot + 1] = { name: b.name, p: t.p, q: t.q, half: b.half, act: null }
                break
            }
        }
        looks = out
    }
    Repeater3D {
        model: 6
        ApPropModel3D {
            id: thing
            required property int index
            readonly property var look: chamber.looks[index] || null
            property string kept: ""
            onLookChanged: if (look) kept = look.name
            dir: chamber.props
            name: kept
            active: kept !== ""
            metre: chamber.metre * chamber.s * chamber.fit(kept)
            visible: look !== null && ready
            // The model stands on its origin: its middle is half its height over it
            position: look ? chamber.v3(chamber.add(look.p, chamber.qr(look.q, [0, -look.half[1], 0]))) : Qt.vector3d(0, 0, 0)
            rotation: look ? Qt.quaternion(look.q[0], look.q[1], look.q[2], look.q[3]) : Qt.quaternion(1, 0, 0, 0)
            pose: look && look.act ? look.act : ({})
        }
    }
}
