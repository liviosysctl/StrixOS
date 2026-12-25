// The drawing in the middle of the slide of Aperture (ApSheet), after the investment slides of
// Aperture Laboratories: the homelab as a building cut open and seen from above at an angle.
// Every network is a room with tiled walls on a common grey base, every machine a box standing in
// its room: white when it runs, orange when it is down, pale when nothing watches it, a ghost
// when it is only planned; how busy it is rises in its side. The box under the pointer says
// what it is. `marks` says where on the drawing the notes of the slide point to.
// The picture itself is ApScene3D, or drawn in lines (ApHouseDrawing); here are the plan of the
// house, what is said over it, and the leaders of the slide's notes to it (ApLeaders).
import QtQuick
import QtQuick.Shapes
import "ApGrid.js" as Grid

Item {
    id: scene

    required property var ap
    /// The name of this machine, to find its box
    property string machine: ""
    /// The grid of the slide, what stands on it and where notes may go, all in the slide's
    /// coordinates (ApSheet): the note at a machine (what the stage marks, what is down) takes a
    /// place that is free, on the grid where it can, near its machine, with its leader to it
    property var grid: null
    property var taken: []
    property rect bounds: Qt.rect(0, 0, width, height)
    /// Where a note of w x h at the point p of the drawing stands, in the drawing's coordinates,
    /// clear of what is taken and of the box it names (its rings around its foot)
    function noteAt(p, w, h, box, more) {
        const r = ApStyle.px(6) + scene.plan.k * 1.5
        const keep = box ? [{ x: scene.x + box.top.x - r, y: scene.y + box.top.y - ApStyle.px(6), width: 2 * r,
            height: scene.at(box.u + 0.5, box.v + 0.5, 0).y - box.top.y + r * scene.fall.uy * 1.6 + ApStyle.px(6) }] : []
        const from = { x: scene.x + p.x, y: scene.y + p.y }
        const at = !scene.grid ? { x: from.x + ApStyle.px(18), y: from.y - ApStyle.px(74) - h, width: w, height: h, on: false }
            : Grid.label(scene.grid, from, w, h, scene.taken.concat(keep, more || []), scene.bounds, { rise: ApStyle.px(40) })
        return Qt.rect(at.x - scene.x, at.y - scene.y, at.width, at.height)
    }
    /// The notes at machines as they stand now, in the slide's coordinates, for the sheet's log
    readonly property var notes: {
        const out = [], here = r => Qt.rect(scene.x + r.x, scene.y + r.y, r.width, r.height)
        if (mark.shows) out.push({ name: "callout", r: here(mark.spot) })
        for (let i = 0; i < faults.count; i++) {
            const f = faults.itemAt(i)
            if (f && f.opacity > 0.5) out.push({ name: "fault:" + f.name, r: here(f.spot) })
        }
        return out
    }
    property color theme: ApStyle.theme

    readonly property var order: ["management", "core", "development", "aperture", "monitoring", "media", "dmz", "clients"]
    function nameOf(a) { return (a.data && a.data.name) || a.title || "" }
    /// What it is known by from one list of the data to the next
    function keyOf(a, i) { return String(a.id !== undefined && a.id !== null ? a.id : nameOf(a) || i) }
    function short(a) { return nameOf(a).replace(/^DEG-/, "") }
    function state(a) {
        if (a.status === "planned") return "planned"
        if (!a.monitoring) return "blind"
        return a.monitoring.status === "up" ? "up" : a.monitoring.status === "down" ? "down" : "blind"
    }

    // The data brings a new list of new objects every time, though mostly only a reading in it is
    // another one. So what the house looks like hangs on `roster` alone: which machines there are
    // and in which network, as text, which is the same as long as they are. From it come the
    // rooms, the arrangement, the plan and the places (`seats`); the readings are laid over the
    // places in `boxes`, and nothing that takes long hangs on those.
    readonly property string roster: JSON.stringify(scene.ap.assets.map((a, i) => [keyOf(a, i), nameOf(a), (a.data && a.data.vlan) || "other"]))
    /// The machines by their networks: [{ net, list: [{ id, name, short }] }]
    readonly property var groups: {
        const by = {}
        for (const [id, name, net] of JSON.parse(scene.roster)) {
            if (!by[net]) by[net] = []
            by[net].push({ id: id, name: name, short: name.replace(/^DEG-/, "") })
        }
        return Object.keys(by).sort((a, b) => {
            const ia = scene.order.indexOf(a), ib = scene.order.indexOf(b)
            return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib) || a.localeCompare(b)
        }).map(net => ({ net: net, list: by[net].slice().sort((a, b) => a.short.localeCompare(b.short)) }))
    }

    // The measures of the building, in sides of a box
    readonly property real gap: 0.4
    readonly property real pad: 0.7
    readonly property real deep: 1 + 2 * pad
    readonly property real wallH: 1.7
    readonly property real baseH: 0.45
    readonly property real street: 1.8
    /// Between two rooms the wall keeps its height only as far as this from the back and is cut
    /// down to `cutH` before it (by whole tiles): the last machine of a room stands behind it
    readonly property real cutAt: 0.8
    readonly property real cutH: 0.425
    /// The room before the house for the conveyor, where the picture is in three dimensions
    readonly property real belt: flat ? 0 : 1.2
    /// How wide the test chamber is, where the portals play (ApPortalScene3D), and how much floor
    /// the room before it has besides: its wall is as high as its round door, and would hide
    /// the machine behind it
    readonly property real chamberW: 3.6
    readonly property real aside: 0.9
    /// The test chamber, as a room of the plan ({ u, v, w }), or null
    readonly property var chamber: plan.rooms.find(r => r.chamber) || null
    /// The QML file of the turret's figure, or nothing (ApScene3D sets its size on the belt)
    property string turretModel: ""
    /// The QML file of the employees' figure (ApPerson3D), or nothing for the drawn ones:
    /// import.sh of ApertureAssets puts it beside the turret's
    property string humanModel: turretModel.replace(/turret\/Turret\.qml$/, "human/Human.qml").replace(/^.*Turret\.qml$/, "")
    /// The folder of the props Livio supplied (ApPropModel3D), beside the turret's figure
    property string propsDir: turretModel.replace(/turret\/Turret\.qml$/, "props/").replace(/^.*Turret\.qml$/, "")
    /// Something loads: GLaDOS thinks; and where there is no test chamber (in the drawing), a
    /// machine restarts or updates or the stage loads something. The conveyor runs. In the
    /// picture in three dimensions what loads plays in the test chamber (ApPortalScene3D), and
    /// a machine that restarts goes through the floor at its own place
    readonly property bool busy: ap.thinking || (chamber === null && (ApStage.load !== null || ap.assets.some(a => ["restarting", "starting", "updating", "rebooting"].includes(a.status || a.state || ""))))
    /// The slide is down and seen: the picture moves
    property bool live: true
    /// Something is carried over the picture: it does not answer the pointer meanwhile
    property bool quiet: false
    onQuietChanged: if (quiet) scene.pointed = ""
    /// Where the leaders of the notes begin: [{ kind, x, y }], in the coordinates of the slide
    /// (of what this stands in). Each runs level out of its note and then straight to the
    /// place `marks` names for its kind, and ends there. A note far from its place gets none.
    property var leaders: []
    /// The turret rides past now (as soon as the picture in three dimensions is there: ApBelt3D)
    signal rideNow()
    property bool rideWanted: false
    onRideNow: if (!solid) rideWanted = true
    /// The turret has fallen into the hatch at the end of the belt, and the hatch shuts
    signal dropped()
    /// Something in the test chamber or at a machine is heard: shoot (the portal gun fires), open
    /// and close (a portal), press (the button), land (a machine that went through the floor is
    /// back on its feet)
    signal sounded(string name)
    /// A motor of the building runs: door (the round door of the test chamber), size 1
    signal moved(string kind, real size)

    /// The picture in three dimensions (ApScene3D), where Qt Quick 3D is there; else the
    /// building is drawn here, in lines
    readonly property bool solid: three.status === Loader.Ready
    /// The building in three dimensions is not only loaded but whole and drawn: it comes together
    /// over some frames, and the ghost stays until then
    readonly property bool shown: solid && three.item.whole
    // How a point of the building falls on the picture: a unit to the right and down the
    // picture for each unit along u, along v and up. The picture in three dimensions is seen
    // at the true angle of the isometric view, the drawing at the flatter one of 2 to 1.
    readonly property var fall: flat ? flatFall : solidFall

    /// The most boxes in one room: a net with more takes several rooms, side by side
    readonly property int most: 8
    /// The measures of the building for ApGrid.rooms
    readonly property var measures: ({ gap: scene.gap, pad: scene.pad, deep: scene.deep, wallH: scene.wallH, baseH: scene.baseH,
        street: scene.street, belt: scene.belt, chamberW: scene.chamberW + scene.aside })
    /// The rooms of the house in order: a room per network, more where a network has more than
    /// `most` machines
    readonly property var parts: {
        const out = []
        for (const g of scene.groups) {
            const n = Math.ceil(g.list.length / scene.most), each = Math.ceil(g.list.length / n)
            for (let i = 0; i < n; i++) out.push({ net: g.net, list: g.list.slice(i * each, (i + 1) * each) })
        }
        return out
    }
    /// The picture in three dimensions will not come (Qt Quick 3D is missing): the drawing stays
    readonly property bool flat: three.status === Loader.Error
    /// The house as the slide arranges it: in two, three or four rows, each as the picture in
    /// three dimensions draws it (with the test chamber, in front by the conveyor) unless that
    /// will not come. The sheet chooses among them where it puts the building (ApGrid.house), so
    /// its place does not change when the picture in three dimensions takes over from its ghost.
    readonly property var buildings: {
        if (scene.parts.length === 0) return []
        const all = scene.parts.concat(scene.flat ? [] : [{ net: "test chamber", list: [], chamber: true }])
        const out = []
        for (let rows = Math.min(2, all.length); rows <= Math.min(4, all.length); rows++) out.push(scene.lay(all, rows))
        return out
    }
    /// The rooms in so many rows (ApGrid.rooms), and in front of the test chamber's wall some of
    /// its width as floor of the room before it
    function lay(all, rows) {
        const a = Grid.rooms(all, scene.measures, rows, scene.fall)
        const i = a.rooms.findIndex(r => r.chamber)
        if (i < 0) return a
        a.rooms[i].w = scene.chamberW
        if (i > 0 && a.rooms[i - 1].row === a.rooms[i].row) { a.rooms[i - 1].w += scene.aside; a.rooms[i].u += scene.aside }
        return a
    }
    readonly property var solidFall: ({ ux: 0.7071, uy: 0.4082, zy: 0.8165 })
    readonly property var flatFall: ({ ux: 0.866, uy: 0.5, zy: 1 })
    /// In how many rows the sheet wants the house (ApGrid.house); 0 lets it choose by its size
    property int rows: 0
    /// The rooms in rows, at a scale of one: the test chamber, where the portals show what is
    /// loading, is the last room of the house, in front by the conveyor; only the picture in
    /// three dimensions has it. It changes only with the rooms and their rows, not with the size
    readonly property var arrangement: {
        if (scene.parts.length === 0) return null
        const all = scene.parts.concat(scene.flat ? [] : [{ net: "test chamber", list: [], chamber: true }])
        const lay = rows => scene.lay(all, rows)
        if (scene.rows > 0) return lay(Math.min(scene.rows, all.length))
        // Unasked: two rows as long as that is enough; with more machines the house gets
        // another row where that keeps the boxes clearly larger
        let best = lay(Math.min(2, all.length))
        for (let rows = 3; rows <= Math.min(all.length, 8); rows++) {
            const more = lay(rows)
            if (Grid.fit(more, Qt.rect(0, 0, scene.width, scene.height)).k > Grid.fit(best, Qt.rect(0, 0, scene.width, scene.height)).k * 1.04) best = more
        }
        return best
    }
    /// The scale and the origin with which the house fills a rectangle of w × h in its middle
    function fitIn(w, h) { return scene.arrangement ? Grid.fit(scene.arrangement, Qt.rect(0, 0, w, h)) : { k: 1, ox: 0, oy: 0 } }
    /// The rooms in rows, and the scale and the origin with which the building fills the item
    readonly property var plan: {
        const a = scene.arrangement
        if (!a) return { rooms: [], k: 1, ox: 0, oy: 0, maxU: 0, maxV: 0, rows: 0 }
        const f = scene.fitIn(scene.width, scene.height)
        return { rooms: a.rooms, k: f.k, ox: f.ox, oy: f.oy, maxU: a.maxU, maxV: a.maxV, rows: a.rows }
    }
    /// Whether a machine (a seat, a box) goes by that name: DEG-CI-01, CI-01 or what stands on it
    function called(b, machine) {
        const want = String(machine || "").toUpperCase(), n = b.name.toUpperCase()
        return want !== "" && (n === want || n === "DEG-" + want || b.short.toUpperCase() === want)
    }
    /// The box of a machine by its name, or null: where it stands and how it is
    function find(machine) { return scene.boxes.find(b => scene.called(b, machine)) || null }
    /// Where a machine stands, by its name, or null: this does not change with its readings
    function seatOf(machine) { return scene.seats.find(b => scene.called(b, machine)) || null }
    /// Where the top of that machine is in this picture, or null: for who points at it
    function spot(machine) {
        const b = scene.seatOf(machine)
        return b ? scene.at(b.u + 0.5, b.v + 0.5, 0.75) : null
    }
    /// Where the conveyor begins
    readonly property point beltStart: scene.at(0.9, plan.maxV - scene.belt / 2 - 0.1, 0.3)
    /// Where GLaDOS starts what loads: the button in the test chamber, or the conveyor
    readonly property point loadSpot: chamber ? scene.at(chamber.u + 0.62, chamber.v + 1.95, 0.72) : beltStart
    function at(u, v, z) { return Qt.point(plan.ox + (u - v) * fall.ux * plan.k, plan.oy + (u + v) * fall.uy * plan.k - (z || 0) * fall.zy * plan.k) }
    /// The point of the floor that lies in the middle of the picture: where the camera of the
    /// picture in three dimensions looks
    readonly property point aim: {
        const a = (width / 2 - plan.ox) / (fall.ux * plan.k), b = (height / 2 - plan.oy) / (fall.uy * plan.k)
        return Qt.point((a + b) / 2, (b - a) / 2)
    }
    /// The building as the box it stands in, from under its floor to the tops of its walls: its
    /// outline in this picture
    readonly property var ground: {
        const corners = []
        if (plan.rooms.length > 0)
            for (const u of [0, plan.maxU]) for (const v of [0, plan.maxV]) for (const z of [-baseH, wallH]) { const c = scene.at(u, v, z); corners.push({ x: c.x, y: c.y }) }
        return Grid.hull(corners)
    }
    /// The place of every machine, the middle of its top, and the corners of it where a leader
    /// ends beside its name, not on it (`side` for one that comes from the right or below,
    /// `back` for one from above): { id, name, short, u, v, room, top, side, back }
    readonly property var seats: {
        const out = []
        plan.rooms.forEach((r, n) => r.list.forEach((m, i) => {
            const u = r.u + scene.pad + i * (1 + scene.gap), v = r.v + scene.pad
            out.push({ id: m.id, name: m.name, short: m.short, u: u, v: v, room: n, top: scene.at(u + 0.5, v + 0.5, 1), side: scene.at(u + 0.88, v + 0.12, 1), back: scene.at(u + 0.1, v + 0.1, 1) })
        }))
        return out
    }
    /// Every box: the machine as the data has it now, on its place
    readonly property var boxes: {
        const by = {}
        scene.ap.assets.forEach((a, i) => by[keyOf(a, i)] = a)
        return seats.filter(p => by[p.id]).map(p => Object.assign({ asset: by[p.id], state: scene.state(by[p.id]) }, p))
    }
    /// The machine the slide already tells of over the building (the core that brings its alert,
    /// ApHanger): it does not say so itself then
    property string told: ""
    /// The machines that are down, the first three: each says so itself on the slide
    readonly property var faulty: boxes.filter(b => b.state === "down").slice(0, 3)
    /// Where an upright leader ends at a machine: from above at the back of its top, or on the lamp
    /// over it where it is down; from below at its foot, so that it does not run over its face
    function tipOf(seat, down, above) {
        return !seat ? Qt.point(0, 0) : !above ? scene.at(seat.u + 0.96, seat.v + 0.96, 0)
            : down && !flat ? scene.at(seat.u + 0.5, seat.v + 0.5, 1.56) : seat.back
    }
    /// Where the machine stands that the stage speaks of, while it does
    readonly property var marked: ApStage.focus && !quiet ? seatOf(ApStage.focus.machine) : null

    /// Where the staff walks: one employee to a room, in the street before it, between `a` and `b`
    /// along it. Each keeps to its own room's length, far enough from the next one's that the two
    /// never stand one before the other, and those along the conveyor turn back well before its
    /// end, so that nobody stands in front of what goes over the roller into the hatch
    readonly property var lanes: !arrangement ? [] : arrangement.rooms.filter(r => !r.chamber).map((r, i) => {
        const front = r.row === arrangement.rows - 1
        const lo = front && r.u < 1 && !flat ? r.u + 1.4 : r.u + 0.6
        const hi = Math.max(lo + 0.2, Math.min(r.u + r.w - 1, front ? arrangement.maxU - 2.75 : Infinity))
        const way = Math.min(hi - lo, 0.8 + (i % 3) * 0.7), from = lo + (hi - lo - way) * ((i * 7) % 3) / 2
        // In the back rows on the edge of their room: the walls of the row before hide the street
        const z = r.v + deep + (front ? 0.36 + 0.14 * (i % 2) : 0.1 * (i % 2) - 0.05)
        return { room: r, z: z, a: i % 2 ? from + way : from, b: i % 2 ? from : from + way }
    })
    /// The rooms with a machine that is down, as text: who works there has gone in to it
    readonly property string alarmed: JSON.stringify([...new Set(boxes.filter(b => b.state === "down").map(b => b.room))])

    /// Where the machine stands that the newest message of the staff is about, or null
    readonly property var toldOf: {
        const list = (scene.ap.staff || []).slice().sort((a, b) => new Date(b.created_at) - new Date(a.created_at))
        const words = list.length > 0 ? String(list[0].text || "").toUpperCase().match(/[A-Z0-9]+(-[A-Z0-9]+)+/g) || [] : []
        for (const w of words) { const b = scene.seatOf(w); if (b) return b }
        return null
    }
    /// Where the notes of the slide point to: a place each, or several of which the nearest counts
    readonly property var marks: {
        if (plan.rooms.length === 0 || seats.length === 0) return ({})
        const mine = seatOf(scene.machine) || seats[seats.length - 1]
        const first = plan.rooms[0]
        const wrong = seatOf(scene.told)
        return {
            alert: wrong ? scene.tipOf(wrong, true, true) : undefined,
            system: mine.side,
            facility: scene.at(first.u + first.w * 0.3, first.v, scene.wallH),
            // The machine the newest message tells of; one that tells of none has no leader
            staff: toldOf ? toldOf.side : undefined
        }
    }
    /// What the leaders should not run over: the tops of the boxes and the names on the walls, as
    /// outlines
    readonly property var written: seats.map(b => [scene.at(b.u, b.v, 1), scene.at(b.u + 1, b.v, 1), scene.at(b.u + 1, b.v + 1, 1), scene.at(b.u, b.v + 1, 1)])
        .concat(plan.rooms.map(r => {
            const h = r.chamber ? 1.47 : 1.075, u0 = r.u + 0.2, u1 = u0 + Math.min(2.8, 0.25 * r.net.length)
            return [scene.at(u0, r.v, h + 0.22), scene.at(u1, r.v, h + 0.22), scene.at(u1, r.v, h - 0.22), scene.at(u0, r.v, h - 0.22)]
        }))

    /// The machine under the pointer, by its name, and the one whose panel is open (ApPanel)
    property string pointed: ""
    property string chosen: ""
    /// A machine has a panel of its own where it is an instance of Incus: it lights up under the
    /// pointer (ApMachines3D), and a click opens it
    function opens(name) {
        const b = ApInstances.there && name !== "" ? scene.boxes.find(o => o.name === name) : null
        return !!b && b.state !== "planned" && String(b.asset.data && b.asset.data.target || "").startsWith("incus-")
    }
    /// Machines that are on their way through the floor just now, by their names (ApMachines3D):
    /// there is nothing to light up then
    property var fallen: ({})
    /// The machine at a place of this picture, by its name, or nothing
    function hit(x, y) {
        let best = "", near = scene.plan.k * 0.75
        for (const b of scene.seats) {
            const d = Math.hypot(b.top.x - x, b.top.y + scene.plan.k * 0.3 - y)
            if (d < near) { near = d; best = b.name }
        }
        return best
    }
    readonly property string lit: chosen !== "" ? chosen : opens(pointed) ? pointed : ""
    onLitChanged: if (lit !== "") ApInstances.expect()
    /// A machine was clicked, or the floor beside them
    signal opened(string name)
    signal missed()

    Loader {
        id: three
        anchors.fill: parent
        // Once the sheet stands (ApStage.wave). Qt Quick 3D may be missing: then this fails and
        // the drawing below stays
        readonly property bool wanted: ApStage.wave >= 2
        asynchronous: true
        onWantedChanged: setSource(wanted ? Qt.resolvedUrl("ApScene3D.qml") : "", { scene: scene })
        Component.onCompleted: if (wanted) setSource(Qt.resolvedUrl("ApScene3D.qml"), { scene: scene })
        // While it comes together it is drawn already, but not seen: what is at nothing is not
        // drawn at all, and would be all at once when it is shown
        opacity: scene.shown ? 1 : 0.002
        scale: scene.shown ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(380); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: ApStyle.ms(420); easing.type: Easing.OutCubic } }
    }

    // Without Qt Quick 3D the building as drawn; while the 3D one is still coming, the same
    // drawing as its ghost, faint and breathing
    ApHouseDrawing {
        id: drawing
        anchors.fill: parent
        scene: scene
        pointed: scene.pointed
        readonly property bool ghost: !scene.flat
        visible: opacity > 0.01
        opacity: scene.shown ? 0 : ghost ? breath : 1
        Behavior on opacity { enabled: scene.shown; NumberAnimation { duration: ApStyle.ms(380); easing.type: Easing.OutCubic } }
        property real breath: 0.3
        SequentialAnimation on breath {
            running: !scene.shown && drawing.ghost && scene.live && !ApStyle.calm
            loops: Animation.Infinite
            NumberAnimation { to: 0.16; duration: 800; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.3; duration: 800; easing.type: Easing.InOutSine }
        }
    }

    // The light around the machine that lights up (ApMachines3D gives it its colour): as the puzzle
    // maker of the game draws it, solid at the edge of the thing and gone a few pixels further out,
    // around its outline only
    Shape {
        id: halo
        readonly property var seat: scene.lit !== "" && !scene.fallen[scene.lit] ? scene.seatOf(scene.lit) : null
        property var kept: null
        onSeatChanged: if (seat) kept = seat
        /// The outline of the box `d` pixels further out, all six corners from its middle
        function around(d) {
            if (!kept) return []
            const u0 = kept.u + 0.04, u1 = kept.u + 0.96, v0 = kept.v + 0.04, v1 = kept.v + 0.96
            const p = [scene.at(u0, v0, 1), scene.at(u1, v0, 1), scene.at(u1, v0, 0), scene.at(u1, v1, 0), scene.at(u0, v1, 0), scene.at(u0, v1, 1)]
            const cx = p.reduce((s, q) => s + q.x, 0) / 6, cy = p.reduce((s, q) => s + q.y, 0) / 6
            const out = p.map(q => { const l = Math.hypot(q.x - cx, q.y - cy) || 1; return Qt.point(q.x + (q.x - cx) / l * d * 1.15, q.y + (q.y - cy) / l * d * 1.15) })
            return out.concat([out[0]])
        }
        opacity: seat ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(100) } }
        preferredRendererType: Shape.CurveRenderer
        component Ring: ShapePath { property real out: 0; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; PathPolyline { path: halo.around(ApStyle.u * out) } }
        Ring { out: 1.5; strokeWidth: 3 * ApStyle.u; strokeColor: Qt.rgba(1, 0.514, 0.13, 0.8) }
        Ring { out: 4; strokeWidth: 2 * ApStyle.u; strokeColor: Qt.rgba(1, 0.514, 0.13, 0.4) }
        Ring { out: 6; strokeWidth: 2 * ApStyle.u; strokeColor: Qt.rgba(1, 0.514, 0.13, 0.16) }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: scene.opens(scene.pointed) ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (scene.opens(scene.pointed)) scene.opened(scene.pointed); else scene.missed()
        onPositionChanged: mouse => {
            if (!scene.quiet) scene.pointed = scene.hit(mouse.x, mouse.y)
        }
        onExited: scene.pointed = ""
    }

    // ------------------------------------------------------------------ The leaders of the notes
    ApLeaders {
        id: leads
        given: scene.leaders.map(l => ({ kind: l.kind, x: l.x - scene.x, y: l.y - scene.y, to: l.to === undefined ? 0 : l.to - scene.x }))
        marks: scene.marks
        names: scene.written
        blocks: scene.taken.map(r => ({ x: r.x - scene.x, y: r.y - scene.y, width: r.width, height: r.height }))
        most: scene.grid ? 4.5 * scene.grid.pitchY : ApStyle.px(560)
        arranging: scene.ap.editing === true
    }

    // ------------------------------------------------------------------ What is said at machines
    // The one the stage marks, and those that are down
    ApSceneMark {
        id: mark
        anchors.fill: parent
        scene: scene
        others: sign.visible ? [{ x: scene.x + sign.x, y: scene.y + sign.y, width: sign.width, height: sign.height }] : []
    }
    Repeater {
        id: faults
        // As many as there can be, whether their machines are down or not: nothing is made or
        // taken away in the moment one goes down
        model: 3
        ApSceneFault {
            required property int index
            drawing: scene
            name: scene.faulty[index] ? scene.faulty[index].name : ""
            marked: mark.cue !== null ? mark.name : ""
            told: scene.told
            // Clear of the note of the stage, of the faults before it, and of the leaders
            others: scene.crowd(index)
        }
    }

    /// What a note at a machine keeps clear of: the note of the stage, the first `n` faults, and
    /// the leaders; in the slide's coordinates
    function crowd(n) {
        const out = [], here = r => out.push({ x: scene.x + r.x, y: scene.y + r.y, width: r.width, height: r.height })
        if (mark.shows) here(mark.spot)
        for (let j = 0; j < n; j++) { const f = faults.itemAt(j); if (f && f.opacity > 0.5) here(f.spot) }
        for (const r of leads.routes)
            for (const [p, q] of [[r.a, r.c], [r.c, r.b]])
                here({ x: Math.min(p.x, q.x) - 1, y: Math.min(p.y, q.y) - 1, width: Math.abs(q.x - p.x) + 2, height: Math.abs(q.y - p.y) + 2 })
        return out
    }
    // The one under the pointer
    ApSceneLook { drawing: scene; others: scene.crowd(faults.count) }

    // What the conveyor carries, said beside it
    Item {
        id: sign
        readonly property var what: ApStage.load
        property var last: null
        onWhatChanged: if (what) last = what
        readonly property point at: scene.chamber ? scene.at(scene.chamber.u + 0.1, scene.chamber.v + scene.deep + 0.45, 0)
            : scene.at(0.3, scene.plan.maxV - scene.belt / 2 + 0.9, 0)
        visible: opacity > 0.01 && scene.solid
        opacity: what !== null && what.label !== "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(240) } }
        x: at.x - width
        y: at.y - height / 2
        width: signed.implicitWidth + ApStyle.px(22)
        height: ApStyle.px(32)
        Rectangle { anchors.fill: parent; color: ApStyle.slateGlass }
        Row {
            id: signed
            anchors.centerIn: parent
            spacing: ApStyle.px(8)
            // A lamp of the sign: blue, it is happening now
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: ApStyle.px(9); height: width; color: ApStyle.blue
                SequentialAnimation on opacity { loops: Animation.Infinite; alwaysRunToEnd: true; running: parent.parent.visible && !ApStyle.calm; NumberAnimation { to: 0.25; duration: 500 } NumberAnimation { to: 1; duration: 500 } }
            }
            ApText { kind: "title"; color: ApStyle.pale; text: parent.parent.last ? parent.parent.last.label : "" }
        }
    }
}
