// The drawing in the middle of the slide of Aperture (ApSheet), after the investment slides of
// Aperture Laboratories: the homelab as a building cut open and seen from above at an angle.
// Every network is a room with tiled walls on a common grey base, every machine a box standing in
// its room: white when it runs, orange when it is down, pale when nothing watches it, a ghost
// when it is only planned; how busy it is rises in its side. The box under the pointer says
// what it is. `marks` says where on the drawing the notes of the slide point to.
import QtQuick
import QtQuick.Effects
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
    /// A place for a note straight over a point of the drawing, above the building, clear of it,
    /// of the notes of the slide and of `more`, with the point under its words, so that its
    /// leader drops straight from under them; or, with `under`, straight below the building, the
    /// leader rising to the point. Null where there is none.
    function over(p, w, h, more, under) {
        if (!scene.arrangement || !scene.grid || scene.plan.rooms.length === 0) return null
        // The building as the box it stands in, from under its floor to the tops of its walls
        const corners = []
        for (const u of [0, scene.plan.maxU]) for (const v of [0, scene.plan.maxV]) for (const z of [-scene.baseH, scene.wallH]) {
            const c = scene.at(u, v, z)
            corners.push({ x: scene.x + c.x, y: scene.y + c.y })
        }
        const house = Grid.hull(corners)
        const all = scene.taken.concat(more || [])
        const gap = ApStyle.px(14), b = scene.bounds
        // The leader drops from under its words, anywhere between their first and their last
        const xs = []
        for (let f = 0; f <= 1; f += 0.25) xs.push(scene.x + p.x - ApStyle.px(10) - f * (w - ApStyle.px(20)))
        xs.splice(0, xs.length, ...xs.filter(x => x >= b.x && x + w <= b.x + b.width))
        // The lowest place that is free, nearest to the point
        const step = ApStyle.px(6) * (under ? 1 : -1)
        for (let y = scene.y + p.y + (under ? ApStyle.px(30) : -h - ApStyle.px(30)); y >= b.y && y + h <= b.y + b.height; y += step)
            for (const x of xs) {
                const r = { x: x, y: y, width: w, height: h }
                const box = [{ x: x - gap, y: y - gap }, { x: x + w + gap, y: y - gap }, { x: x + w + gap, y: y + h + gap }, { x: x - gap, y: y + h + gap }]
                if (Grid.convexMeet(box, house) || all.some(t => Grid.meets(t, r, gap))) continue
                return Qt.rect(x - scene.x, y - scene.y, w, h)
            }
        return null
    }
    /// The notes at machines as they stand now, in the slide's coordinates, for the sheet's log
    readonly property var notes: {
        const out = []
        if (mark.visible && mark.box) out.push({ name: "callout", r: Qt.rect(scene.x + plateOf.spot.x, scene.y + plateOf.spot.y, plateOf.spot.width, plateOf.spot.height) })
        for (let i = 0; i < faults.count; i++) {
            const f = faults.itemAt(i)
            if (f && f.opacity > 0.5) out.push({ name: "fault:" + f.name, r: Qt.rect(scene.x + f.spot.x, scene.y + f.spot.y, f.spot.width, f.spot.height) })
        }
        return out
    }
    property color theme: ApStyle.theme

    readonly property var order: ["management", "core", "development", "aperture", "monitoring", "media", "dmz", "clients"]
    function short(a) { return ((a.data && a.data.name) || a.title || "").replace(/^DEG-/, "") }
    function state(a) {
        if (a.status === "planned") return "planned"
        if (!a.monitoring) return "blind"
        return a.monitoring.status === "up" ? "up" : a.monitoring.status === "down" ? "down" : "blind"
    }
    readonly property var groups: {
        const by = {}
        for (const a of scene.ap.assets) {
            const net = (a.data && a.data.vlan) || "other"
            if (!by[net]) by[net] = []
            by[net].push(a)
        }
        return Object.keys(by).sort((a, b) => {
            const ia = scene.order.indexOf(a), ib = scene.order.indexOf(b)
            return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib) || a.localeCompare(b)
        }).map(net => ({ net: net, list: by[net].slice().sort((a, b) => scene.short(a).localeCompare(scene.short(b))) }))
    }

    // The measures of the building, in sides of a box
    readonly property real gap: 0.4
    readonly property real pad: 0.7
    readonly property real deep: 1 + 2 * pad
    readonly property real wallH: 1.7
    readonly property real baseH: 0.45
    readonly property real street: 1.5
    /// The room before the house for the conveyor, where the picture is in three dimensions
    readonly property real belt: solid ? 1.2 : 0
    /// How wide the test chamber is, where the portals play (ApPortalScene3D)
    readonly property real chamberW: 3.6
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
    onQuietChanged: if (quiet) scene.pointed = null
    /// Where the leaders of the notes begin: [{ kind, x, y }], in the coordinates of the slide
    /// (of what this stands in). Each runs level out of its note and then straight to the
    /// place `marks` names for its kind, and ends there. A note far from its place gets none.
    property var leaders: []
    /// The turret rides past now
    signal rideNow()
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
    /// The building in three dimensions is not only loaded but drawn: its first frames take a
    /// moment after loading, and the ghost stays until then
    property bool shown: false
    onSolidChanged: if (solid) firstFrames.restart(); else { firstFrames.stop(); shown = false }
    Timer { id: firstFrames; interval: 450; onTriggered: scene.shown = true }
    // How a point of the building falls on the picture: a unit to the right and down the
    // picture for each unit along u, along v and up. The picture in three dimensions is seen
    // at the true angle of the isometric view, the drawing at the flatter one of 2 to 1.
    readonly property var fall: solid ? solidFall : flatFall

    /// The most boxes in one room: a net with more takes several rooms, side by side
    readonly property int most: 8
    /// The measures of the building for ApGrid.rooms
    readonly property var measures: ({ gap: scene.gap, pad: scene.pad, deep: scene.deep, wallH: scene.wallH, baseH: scene.baseH,
        street: scene.street, belt: scene.belt, chamberW: scene.chamberW })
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
        const m = Object.assign({}, scene.measures, { belt: scene.flat ? 0 : 1.2 })
        const out = []
        for (let rows = Math.min(2, all.length); rows <= Math.min(4, all.length); rows++) out.push(Grid.rooms(all, m, rows, scene.flat ? scene.flatFall : scene.solidFall))
        return out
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
        const all = scene.parts.concat(scene.solid ? [{ net: "test chamber", list: [], chamber: true }] : [])
        const lay = rows => Grid.rooms(all, scene.measures, rows, scene.fall)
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
    /// The box of a machine by its name (DEG-CI-01, CI-01 or what stands on it), or null
    function find(machine) {
        const want = String(machine || "").toUpperCase()
        return scene.boxes.find(b => {
            const n = ((b.asset.data && b.asset.data.name) || b.asset.title || "").toUpperCase()
            return n === want || n === "DEG-" + want || scene.short(b.asset).toUpperCase() === want
        }) || null
    }
    /// Where the top of that machine is in this picture, or null: for who points at it
    function spot(machine) {
        const b = scene.find(machine)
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
    /// Every box: the machine, where it stands and the middle of its top
    readonly property var boxes: {
        const out = []
        for (const r of plan.rooms)
            r.list.forEach((a, i) => {
                const u = r.u + scene.pad + i * (1 + scene.gap), v = r.v + scene.pad
                out.push({ asset: a, u: u, v: v, top: scene.at(u + 0.5, v + 0.5, 1), state: scene.state(a) })
            })
        return out
    }
    /// Where the notes of the slide point to
    readonly property var marks: {
        if (plan.rooms.length === 0 || boxes.length === 0) return ({})
        const mine = boxes.find(b => scene.machine !== "" && ("DEG-" + scene.short(b.asset)).toUpperCase() === scene.machine.toUpperCase()) || boxes[boxes.length - 1]
        const cores = plan.rooms.find(r => r.net === "aperture") || plan.rooms[0]
        const first = plan.rooms[0]
        // The staff note points at an employee along the conveyor, where they stand about
        // before their room (ApScene3D): the one nearest to the note
        const workers = plan.rooms.map((r, i) => ({ r: r, i: i })).filter(o => !o.r.chamber && o.r.row === plan.rows - 1)
            .map(o => scene.at(o.r.u + o.r.w * (0.3 + 0.4 * ((o.i * 7) % 3) / 2), o.r.v + scene.deep + 0.45 + 0.3 * (o.i % 2), 0.75))
        return {
            system: mine.top,
            facility: scene.at(first.u + first.w * 0.3, first.v, scene.wallH),
            staff: workers.length > 0 ? workers : scene.at(cores.u + cores.w / 2, cores.v + scene.deep, 0)
        }
    }

    property var pointed: null

    // A leader from a point to a note in two pieces, up or down and then across, solid or dotted:
    // thin and in the slate of the ink, as the slides draw theirs
    component Leader: Item {
        id: lead
        property point from
        property rect to
        property color color: ApStyle.rule
        property bool dotted: false
        readonly property var path: Grid.leader({ x: from.x, y: from.y }, { x: to.x, y: to.y, width: to.width, height: to.height })
        readonly property real dot: Math.max(1, Math.round(2 * ApStyle.u))
        Repeater {
            model: lead.dotted ? 0 : 2
            Rectangle {
                required property int index
                readonly property var a: index === 0 ? lead.from : lead.path.corner
                readonly property var b: index === 0 ? lead.path.corner : lead.path.end
                x: Math.min(a.x, b.x) - (a.x === b.x ? width / 2 : 0)
                y: Math.min(a.y, b.y) - (a.y === b.y ? height / 2 : 0)
                width: a.x === b.x ? ApStyle.leader : Math.abs(b.x - a.x)
                height: a.y === b.y ? ApStyle.leader : Math.abs(b.y - a.y)
                antialiasing: true
                color: lead.color
            }
        }
        // Dotted: a dot every three of its widths along both pieces
        readonly property real up: Math.abs(path.corner.y - from.y)
        readonly property real across: Math.abs(path.end.x - path.corner.x)
        Repeater {
            model: lead.dotted ? Math.floor((lead.up + lead.across) / (3 * lead.dot)) : 0
            Rectangle {
                required property int index
                readonly property real at: index * 3 * lead.dot
                readonly property bool first: at < lead.up
                x: (first ? lead.from.x : lead.path.corner.x + Math.sign(lead.path.end.x - lead.path.corner.x) * (at - lead.up)) - width / 2
                y: (first ? lead.from.y + Math.sign(lead.path.corner.y - lead.from.y) * at : lead.path.corner.y) - height / 2
                width: lead.dot; height: lead.dot
                color: lead.color
            }
        }
    }
    onPlanChanged: canvas.requestPaint()
    onThemeChanged: canvas.requestPaint()
    onPointedChanged: canvas.requestPaint()

    Loader {
        id: three
        anchors.fill: parent
        // Once the sheet stands (ApStage.wave). Qt Quick 3D may be missing: then this fails and
        // the drawing below stays
        readonly property bool wanted: ApStage.wave >= 2
        asynchronous: true
        onWantedChanged: setSource(wanted ? Qt.resolvedUrl("ApScene3D.qml") : "", { scene: scene })
        Component.onCompleted: if (wanted) setSource(Qt.resolvedUrl("ApScene3D.qml"), { scene: scene })
        opacity: scene.shown ? 1 : 0
        scale: scene.shown ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        // Without Qt Quick 3D the building as drawn; while the 3D one is still coming, the same
        // drawing as its ghost, faint and breathing
        visible: !scene.shown
        onVisibleChanged: if (visible) requestPaint()
        readonly property bool ghost: three.status !== Loader.Error
        opacity: ghost ? breath : 1
        property real breath: 0.3
        SequentialAnimation on breath {
            running: canvas.visible && canvas.ghost
            loops: Animation.Infinite
            NumberAnimation { to: 0.16; duration: 800; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.3; duration: 800; easing.type: Easing.InOutSine }
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const p = scene.plan, k = p.k
            if (p.rooms.length === 0) return
            const P = (u, v, z) => scene.at(u, v, z)
            const quad = (pts, fill, stroke, width) => {
                ctx.beginPath()
                ctx.moveTo(pts[0].x, pts[0].y)
                for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y)
                ctx.closePath()
                if (fill) { ctx.fillStyle = fill; ctx.fill() }
                if (stroke) { ctx.strokeStyle = stroke; ctx.lineWidth = width || 1; ctx.stroke() }
            }
            const line = (a, b, stroke, width) => { ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y); ctx.strokeStyle = stroke; ctx.lineWidth = width || 1; ctx.stroke() }
            const dark = "#585c5f", darker = "#45494c", tile = "rgba(0,0,0,0.13)", ink = "#1b1e21"
            ctx.lineJoin = "round"

            // The base: its top in the colour of the slide, its sides dark
            const U = p.maxU, V = p.maxV, m = -0.6
            quad([P(m, V, 0), P(U, V, 0), P(U, V, -scene.baseH), P(m, V, -scene.baseH)], dark)
            quad([P(U, m, 0), P(U, V, 0), P(U, V, -scene.baseH), P(U, m, -scene.baseH)], darker)
            quad([P(m, m, 0), P(U, m, 0), P(U, V, 0), P(m, V, 0)], "#c9ccd3", darker, 1)

            // The people of the slides: black, a round head over a body that widens to the feet
            const person = (u, v, h) => {
                const f = P(u, v, 0), s = h * k
                ctx.fillStyle = ink
                ctx.beginPath(); ctx.arc(f.x, f.y - s * 0.82, s * 0.17, 0, 2 * Math.PI); ctx.fill()
                ctx.beginPath()
                ctx.moveTo(f.x - s * 0.13, f.y - s * 0.62); ctx.lineTo(f.x + s * 0.13, f.y - s * 0.62)
                ctx.lineTo(f.x + s * 0.2, f.y - s * 0.3); ctx.lineTo(f.x + s * 0.12, f.y - s * 0.3); ctx.lineTo(f.x + s * 0.12, f.y)
                ctx.lineTo(f.x + s * 0.02, f.y); ctx.lineTo(f.x, f.y - s * 0.26); ctx.lineTo(f.x - s * 0.02, f.y)
                ctx.lineTo(f.x - s * 0.12, f.y); ctx.lineTo(f.x - s * 0.12, f.y - s * 0.3); ctx.lineTo(f.x - s * 0.2, f.y - s * 0.3)
                ctx.closePath(); ctx.fill()
            }

            for (const r of p.rooms) {
                const u0 = r.u, u1 = r.u + r.w, v0 = r.v, v1 = r.v + scene.deep, H = scene.wallH
                // The floor and its tiles
                quad([P(u0, v0, 0), P(u1, v0, 0), P(u1, v1, 0), P(u0, v1, 0)], "#ffffff", darker, 1)
                for (let u = u0 + 0.85; u < u1 - 0.1; u += 0.85) line(P(u, v0, 0), P(u, v1, 0), tile)
                for (let v = v0 + 0.85; v < v1 - 0.1; v += 0.85) line(P(u0, v, 0), P(u1, v, 0), tile)
                // The two walls behind, tiled, with their dark tops
                quad([P(u0, v0, 0), P(u1, v0, 0), P(u1, v0, H), P(u0, v0, H)], "#f7f8f8", darker, 1)
                quad([P(u0, v0, 0), P(u0, v1, 0), P(u0, v1, H), P(u0, v0, H)], "#e6e9ea", darker, 1)
                for (let z = 0.425; z < H - 0.1; z += 0.425) { line(P(u0, v0, z), P(u1, v0, z), tile); line(P(u0, v0, z), P(u0, v1, z), tile) }
                for (let u = u0 + 0.85; u < u1 - 0.1; u += 0.85) line(P(u, v0, 0), P(u, v0, H), tile)
                for (let v = v0 + 0.85; v < v1 - 0.1; v += 0.85) line(P(u0, v, 0), P(u0, v, H), tile)
                const t = 0.16
                quad([P(u0 - t, v0 - t, H), P(u1, v0 - t, H), P(u1, v0, H), P(u0, v0, H)], dark, darker, 1)
                quad([P(u0 - t, v0 - t, H), P(u0, v0, H), P(u0, v1, H), P(u0 - t, v1, H)], dark, darker, 1)
                quad([P(u1, v0 - t, H), P(u1, v0, H), P(u1, v0, 0), P(u1, v0 - t, 0)], darker)
                quad([P(u0 - t, v1, H), P(u0, v1, H), P(u0, v1, 0), P(u0 - t, v1, 0)], dark)

                // The machines
                r.list.forEach((a, i) => {
                    const u = r.u + scene.pad + i * (1 + scene.gap), v = r.v + scene.pad
                    const st = scene.state(a), hot = scene.pointed === a
                    const load = Math.min(1, ((a.monitoring && a.monitoring.cpu) || 0) / 100)
                    const A = P(u, v, 1), B = P(u + 1, v, 1), C = P(u + 1, v + 1, 1), D = P(u, v + 1, 1)
                    const C0 = P(u + 1, v + 1, 0), D0 = P(u, v + 1, 0), B0 = P(u + 1, v, 0)
                    if (st === "planned") {
                        ctx.setLineDash([3, 3])
                        quad([A, B, C, D], null, dark, 1); quad([D, C, C0, D0], null, dark, 1); quad([C, B, B0, C0], null, dark, 1)
                        ctx.setLineDash([])
                    } else {
                        const edge = st === "down" ? "#d9620a" : darker
                        quad([D, C, C0, D0], st === "down" ? "#ffd9b8" : st === "up" ? "#f3f4f5" : "#dfe2e4", edge, 1)
                        quad([C, B, B0, C0], st === "down" ? "#ffc594" : st === "up" ? "#dcdfe1" : "#cfd3d5", edge, 1)
                        if (st === "up" && load > 0.02) {
                            const C1 = P(u + 1, v + 1, load), B1 = P(u + 1, v, load)
                            quad([C1, B1, B0, C0], load > 0.85 ? "#ff9a4d" : Qt.tint("#ffffff", Qt.rgba(scene.theme.r, scene.theme.g, scene.theme.b, 0.75)))
                            quad([C, B, B0, C0], null, edge, 1)
                        }
                        quad([A, B, C, D], st === "down" ? "#ffe9d6" : hot ? "#eef1f2" : "#ffffff", edge, 1)
                    }
                    // Its name on its face, along the edge
                    const parts = scene.short(a).split("-")
                    ctx.save()
                    ctx.transform(0.866, 0.5, 0, 1, D.x, D.y)
                    ctx.fillStyle = st === "down" ? "#a34400" : st === "up" ? ink : "rgba(0,0,0,0.45)"
                    ctx.textAlign = "center"
                    ctx.font = "italic bold " + Math.max(7, Math.round(k * 0.3)) + "px '" + ApStyle.sans + "'"
                    ctx.fillText(parts[0] || "", k * 0.58, k * 0.46)
                    ctx.font = Math.max(6, Math.round(k * 0.24)) + "px '" + ApStyle.mono + "'"
                    ctx.fillText(parts.slice(1).join("-"), k * 0.58, k * 0.78)
                    ctx.restore()
                })
                // The name of the room along its front edge
                ctx.save()
                const n = P(u0 + 0.15, v1, 0)
                ctx.transform(0.866, 0.5, 0, 1, n.x, n.y)
                ctx.fillStyle = ink
                ctx.font = "italic bold " + Math.max(8, Math.round(k * 0.3)) + "px '" + ApStyle.sans + "'"
                ctx.textAlign = "left"
                ctx.fillText(r.net, 0, k * 0.42)
                ctx.restore()
            }
            // Somebody is always about
            person(0.5, V - 0.9, 1.1)
            person(U - 1.1, (scene.deep + scene.street * 0.5), 1.1)
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onPositionChanged: mouse => {
            if (scene.quiet) return
            let best = null, near = scene.plan.k * 0.75
            for (const b of scene.boxes) {
                const d = Math.hypot(b.top.x - mouse.x, b.top.y + scene.plan.k * 0.3 - mouse.y)
                if (d < near) { near = d; best = b }
            }
            scene.pointed = best ? best.asset : null
        }
        onExited: scene.pointed = null
    }

    // What the box under the pointer is
    Rectangle {
        id: note
        readonly property var box: scene.pointed ? scene.boxes.find(b => b.asset === scene.pointed) : null
        readonly property var mon: scene.pointed ? scene.pointed.monitoring : null
        visible: !!box
        x: box ? Math.max(0, Math.min(scene.width - width, box.top.x - width / 2)) : 0
        y: box ? box.top.y - height - scene.plan.k * 0.7 : 0
        width: said.width + ApStyle.px(22)
        height: said.height + ApStyle.px(14)
        color: ApStyle.slateGlass
        Column {
            id: said
            anchors.centerIn: parent
            spacing: ApStyle.px(1)
            ApText { kind: "title"; color: ApStyle.pale; text: scene.pointed ? ((scene.pointed.data && scene.pointed.data.name) || scene.pointed.title || "") : "" }
            ApText {
                kind: "legal"
                color: ApStyle.paleSoft
                text: {
                    const a = scene.pointed
                    if (!a) return ""
                    const where = [a.data && a.data.vlan, a.data && a.data.address].filter(v => !!v).join(" · ")
                    const pc = v => v === null || v === undefined ? "–" : Math.round(v) + " %"
                    const how = a.status === "planned" ? "planned" : !note.mon ? "not watched" : note.mon.status !== "up" ? note.mon.status
                        : "cpu " + pc(note.mon.cpu) + " · mem " + pc(note.mon.memory) + " · disk " + pc(note.mon.disk)
                    return where + "\n" + how
                }
            }
        }
    }

    // ------------------------------------------------------------------ The leaders of the notes
    // Each is one run across and one up or down, ending in a dot at its place: across first,
    // unless that would cross another leader, then up or down first. While the notes are
    // arranged (ap.editing) they draw back into their dot, which goes into the note, and grow out of
    // it again when that is done.
    Canvas {
        id: lines
        x: -scene.x
        y: -scene.y
        width: scene.parent ? scene.parent.width : 0
        height: scene.parent ? scene.parent.height : 0
        /// The leaders last given, kept while they draw back (the sheet gives none meanwhile)
        property var kept: []
        readonly property var given: scene.leaders
        onGivenChanged: if (given.length > 0 || !scene.ap.editing) kept = given
        /// How far they reach, from 0 (in their dot) to 1
        property real reach: 1
        readonly property bool arranging: scene.ap.editing === true
        onArrangingChanged: {
            reachTo.stop()
            reachTo.to = arranging ? 0 : 1
            reachTo.duration = arranging ? 200 : 240
            reachTo.easing.type = arranging ? Easing.InCubic : Easing.OutCubic
            reachTo.start()
        }
        NumberAnimation { id: reachTo; target: lines; property: "reach" }
        /// Each leader as its three points: from the note, the corner, the place
        /// The longest leader: a note further from its place than this gets none, and the
        /// place says what it is about by itself
        readonly property real reachMost: scene.grid ? 4.5 * scene.grid.pitchY : ApStyle.px(560)
        readonly property var routes: {
            const out = []
            for (const a of kept) {
                const at = scene.marks[a.kind]
                // Of several places, the nearest
                const far = p => Math.abs(scene.x + p.x - a.x) + Math.abs(scene.y + p.y - a.y)
                const to = Array.isArray(at) ? at.slice().sort((p, q) => far(p) - far(q))[0] : at
                if (to && Math.abs(scene.x + to.x - a.x) + Math.abs(scene.y + to.y - a.y) <= reachMost)
                    out.push({ a: { x: a.x, y: a.y }, b: { x: scene.x + to.x, y: scene.y + to.y } })
            }
            const runs = r => [[r.a, r.c], [r.c, r.b]]
            const across = r => ({ x: r.b.x, y: r.a.y })
            const upFirst = r => ({ x: r.a.x, y: r.b.y })
            // Two runs cross where one is level, the other upright and each passes the other
            const cross = (p, q) => {
                const level = s => s[0].y === s[1].y, lo = (s, k) => Math.min(s[0][k], s[1][k]), hi = (s, k) => Math.max(s[0][k], s[1][k])
                if (level(p) === level(q)) return false
                const h = level(p) ? p : q, v = level(p) ? q : p
                return v[0].x > lo(h, "x") && v[0].x < hi(h, "x") && h[0].y > lo(v, "y") && h[0].y < hi(v, "y")
            }
            for (const r of out) r.c = across(r)
            for (const r of out) {
                const others = out.filter(o => o !== r)
                const crosses = () => runs(r).some(p => others.some(o => runs(o).some(q => cross(p, q))))
                if (crosses()) {
                    r.c = upFirst(r)
                    if (crosses()) r.c = across(r)
                }
            }
            return out
        }
        readonly property var seen: [routes, reach, width, height]
        onSeenChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = ApStyle.rule
            ctx.lineWidth = ApStyle.leader
            ctx.lineCap = "butt"
            for (const r of routes) {
                const first = Math.hypot(r.c.x - r.a.x, r.c.y - r.a.y), second = Math.hypot(r.b.x - r.c.x, r.b.y - r.c.y)
                let left = (first + second) * reach
                const tip = left <= first
                    ? { x: r.a.x + (r.c.x - r.a.x) * (first ? left / first : 0), y: r.a.y + (r.c.y - r.a.y) * (first ? left / first : 0) }
                    : { x: r.c.x + (r.b.x - r.c.x) * (second ? (left - first) / second : 0), y: r.c.y + (r.b.y - r.c.y) * (second ? (left - first) / second : 0) }
                if (reach > 0) {
                    ctx.beginPath()
                    ctx.moveTo(r.a.x, r.a.y)
                    if (left > first) ctx.lineTo(r.c.x, r.c.y)
                    ctx.lineTo(tip.x, tip.y)
                    ctx.stroke()
                }
                // It ends in a dot on what it is about
                if (reach >= 1) {
                    ctx.fillStyle = ApStyle.rule
                    ctx.beginPath()
                    ctx.arc(r.b.x, r.b.y, ApStyle.dot / 2, 0, 2 * Math.PI)
                    ctx.fill()
                }
            }
        }
    }

    // ------------------------------------------------------------------ What the stage marks
    // One machine, with rings that spread on the floor around it, a post up from its top and a
    // note on the post, written while one watches (ApStage.focus)
    Item {
        id: mark
        readonly property var cue: ApStage.focus
        property var last: null
        onCueChanged: if (cue) { last = cue; written.restart() }
        readonly property var box: last ? scene.boxes.find(b => {
            const n = ((b.asset.data && b.asset.data.name) || b.asset.title || "").toUpperCase(), want = last.machine.toUpperCase()
            return n === want || n === "DEG-" + want || scene.short(b.asset).toUpperCase() === want
        }) || null : null
        readonly property color tint: ApStyle.mood(last ? last.tone : "info")
        readonly property point foot: box ? scene.at(box.u + 0.5, box.v + 0.5, 0) : Qt.point(0, 0)
        property real typed: 0
        NumberAnimation { id: written; target: mark; property: "typed"; from: 0; to: 1; duration: 500 + (mark.last ? mark.last.note.length * 30 : 0) }
        anchors.fill: parent
        opacity: cue !== null && box && !scene.quiet ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 260 } }

        // The rings on the floor: a circle there is this ellipse in the picture
        Repeater {
            model: 3
            Rectangle {
                id: ring
                required property int index
                property real grow: 0
                readonly property real r: scene.plan.k * (0.8 + grow * 0.9)
                x: mark.foot.x - width / 2
                y: mark.foot.y - height / 2
                width: 2 * r * scene.fall.ux * 1.414
                height: 2 * r * scene.fall.uy * 1.414
                radius: height / 2
                color: "transparent"
                border.width: ApStyle.leader
                border.color: mark.tint
                opacity: (1 - grow) * 0.9
                SequentialAnimation on grow {
                    loops: Animation.Infinite
                    running: mark.visible
                    PauseAnimation { duration: ring.index * 520 }
                    NumberAnimation { from: 0; to: 1; duration: 1560; easing.type: Easing.OutCubic }
                    PauseAnimation { duration: (2 - ring.index) * 520 }
                }
            }
        }
        // The post, dotted, and the note on it, in a free place near the machine; its size is
        // that of the whole note, so it does not move while the note is written
        ApText { id: wholeName; visible: false; kind: "title"; elide: Text.ElideNone; text: plateOf.name }
        ApText {
            id: wholeNote
            visible: false
            width: Math.min(implicitWidth, ApStyle.px(340))
            kind: "body"; wrapMode: Text.Wrap; maximumLineCount: 4
            text: ApStyle.unwidowed(mark.last ? mark.last.note : "")
        }
        Leader {
            dotted: true
            from: mark.box ? mark.box.top : Qt.point(0, 0)
            to: Qt.rect(plateOf.x, plateOf.y, plateOf.width, plateOf.height)
        }
        Item {
            id: plateOf
            readonly property string name: mark.box ? ((mark.box.asset.data && mark.box.asset.data.name) || mark.box.asset.title || "") : ""
            readonly property real wide: Math.max(ApStyle.px(180), Math.min(ApStyle.px(380), Math.max(wholeName.implicitWidth, wholeNote.width) + ApStyle.px(14 + 14)))
            readonly property real high: wholeName.implicitHeight + ApStyle.px(2) + (wholeNote.text !== "" ? wholeNote.implicitHeight : 0) + 2 * ApStyle.px(14)
            readonly property rect spot: mark.box ? scene.noteAt(mark.box.top, wide, high, mark.box, []) : Qt.rect(0, 0, wide, high)
            x: spot.x
            y: spot.y
            width: wide
            height: high
            Behavior on x { enabled: mark.visible; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: mark.visible; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            scale: mark.cue ? 1 : 0.9
            transformOrigin: Item.BottomLeft
            Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
            // It stands over the drawing on the card of the slides' "FACT:" notes, pale glass
            // with a light inner edge; what it is about is said by the rings around the machine
            Rectangle {
                anchors.fill: parent
                radius: ApStyle.cardRound
                color: ApStyle.card
                border.width: Math.max(1, Math.round(2 * ApStyle.u))
                border.color: ApStyle.cardEdge
            }
            Column {
                id: words
                x: ApStyle.px(14)
                y: ApStyle.px(14)
                width: parent.width - x - ApStyle.px(14)
                spacing: ApStyle.px(2)
                ApText { kind: "title"; elide: Text.ElideNone; color: mark.last && (mark.last.tone === "alert" || mark.last.tone === "bad") ? ApStyle.orangeText : ApStyle.ink; text: plateOf.name }
                ApText {
                    width: Math.min(implicitWidth, ApStyle.px(340))
                    kind: "body"
                    color: ApStyle.inkSoft
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    readonly property string all: mark.last ? ApStyle.held(mark.last.note) : ""
                    text: ApStyle.wholeTyped(all, Math.ceil(all.length * mark.typed)) + (mark.typed < 1 ? "▌" : "")
                    visible: all !== ""
                }
            }
        }
    }

    // ------------------------------------------------------------------ What is down
    // A machine that is down says so itself, once on the slide: a fine orange ring spreading on
    // the floor around its box, and a note in the free ground over the building, its name in
    // the orange of the fault and the incident that is open for it, with a leader dropping
    // straight to the top of the box
    Repeater {
        id: faults
        model: scene.boxes.filter(b => b.state === "down").slice(0, 3)
        Item {
            id: fault
            required property var modelData
            required property int index
            readonly property real wide: Math.max(ApStyle.px(150), Math.min(ApStyle.px(300), Math.max(faultLead.implicitWidth, faultBody.implicitWidth)))
            readonly property real high: faultLead.implicitHeight + (faultBody.visible ? faultBody.implicitHeight : 0)
            /// Over the building, or a free place near its machine: clear of the note of the stage
            /// and of the faults before it
            readonly property var more: {
                const out = []
                if (mark.visible && mark.box) out.push({ x: scene.x + plateOf.spot.x, y: scene.y + plateOf.spot.y, width: plateOf.spot.width, height: plateOf.spot.height })
                for (let j = 0; j < index; j++) {
                    const f = faults.itemAt(j)
                    if (f && f.opacity > 0.5) out.push({ x: scene.x + f.spot.x, y: scene.y + f.spot.y, width: f.spot.width, height: f.spot.height })
                }
                // and of the leaders of the notes
                for (const r of lines.routes)
                    for (const [p, q] of [[r.a, r.c], [r.c, r.b]])
                        out.push({ x: Math.min(p.x, q.x) - 1, y: Math.min(p.y, q.y) - 1, width: Math.abs(q.x - p.x) + 2, height: Math.abs(q.y - p.y) + 2 })
                return out
            }
            readonly property var overIt: scene.over(modelData.top, wide, high, more, false)
            readonly property var underIt: overIt === null ? scene.over(modelData.top, wide, high, more, true) : null
            readonly property bool straight: overIt !== null || underIt !== null
            readonly property rect spot: overIt !== null ? overIt : underIt !== null ? underIt : scene.noteAt(modelData.top, wide, high, modelData, more)
            readonly property string name: (modelData.asset.data && modelData.asset.data.name) || modelData.asset.title || ""
            readonly property var incident: scene.ap.incidents.find(i => (i.title || "").indexOf(fault.name) >= 0) || null
            readonly property point foot: scene.at(modelData.u + 0.5, modelData.v + 0.5, 0)
            // The stage speaks of this very machine: its own note stands there then
            readonly property string marked: mark.cue !== null && mark.box !== null ? ((mark.box.asset.data && mark.box.asset.data.name) || mark.box.asset.title || "") : ""
            // Not before the building stands: its place is the building's; and not while a note
            // is carried, when the building may be on its way elsewhere
            opacity: (marked !== "" && marked === name) || !scene.shown || scene.quiet ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 200 } }
            Rectangle {
                id: alarm
                property real grow: 0
                readonly property real r: scene.plan.k * (0.75 + grow * 0.7)
                x: fault.foot.x - width / 2
                y: fault.foot.y - height / 2
                width: 2 * r * scene.fall.ux * 1.414
                height: 2 * r * scene.fall.uy * 1.414
                radius: height / 2
                color: "transparent"
                border.width: ApStyle.leader
                border.color: ApStyle.orange
                opacity: (1 - grow) * 0.9
                NumberAnimation on grow { running: scene.live && scene.visible; loops: Animation.Infinite; from: 0; to: 1; duration: 1800; easing.type: Easing.OutCubic }
            }
            // Straight down from under its words to the top of the box, or up to it from under the
            // building, ending in a dot there
            Item {
                visible: fault.straight
                x: fault.modelData.top.x
                readonly property real from: fault.overIt !== null ? fault.spot.y + fault.spot.height + ApStyle.px(6) : fault.spot.y - ApStyle.px(6)
                Rectangle { x: -width / 2; y: Math.min(parent.from, fault.modelData.top.y); width: ApStyle.leader; height: Math.abs(fault.modelData.top.y - parent.from); antialiasing: true; color: ApStyle.rule }
                Rectangle { x: -width / 2; y: fault.modelData.top.y - height / 2; width: ApStyle.dot; height: width; radius: width / 2; antialiasing: true; color: ApStyle.rule }
            }
            Leader { visible: !fault.straight; from: fault.modelData.top; to: fault.spot }
            Column {
                x: fault.spot.x
                y: fault.spot.y
                Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                ApText { id: faultLead; kind: "title"; size: 20; elide: Text.ElideNone; color: ApStyle.orangeText; text: ApStyle.whole(fault.name) + " is down" }
                ApText {
                    id: faultBody
                    visible: fault.incident !== null
                    size: 16
                    elide: Text.ElideNone
                    text: !fault.incident ? "" : (fault.incident.key || "Incident")
                        + (fault.incident.created_at ? ", since " + Qt.formatDateTime(new Date(fault.incident.created_at), "HH:mm") : "") + "."
                }
            }
        }
    }

    // What the conveyor carries, said beside it
    Item {
        readonly property var what: ApStage.load
        property var last: null
        onWhatChanged: if (what) last = what
        readonly property point at: scene.chamber ? scene.at(scene.chamber.u + 0.1, scene.chamber.v + scene.deep + 0.45, 0)
            : scene.at(0.3, scene.plan.maxV - scene.belt / 2 + 0.9, 0)
        visible: opacity > 0.01 && scene.solid
        opacity: what !== null && what.label !== "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 240 } }
        x: at.x - width
        y: at.y - height / 2
        width: sign.implicitWidth + ApStyle.px(22)
        height: ApStyle.px(32)
        Rectangle { anchors.fill: parent; color: ApStyle.slateGlass }
        Row {
            id: sign
            anchors.centerIn: parent
            spacing: ApStyle.px(8)
            // A lamp of the sign: blue, it is happening now
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: ApStyle.px(9); height: width; color: ApStyle.blue
                SequentialAnimation on opacity { loops: Animation.Infinite; running: parent.parent.visible; NumberAnimation { to: 0.25; duration: 500 } NumberAnimation { to: 1; duration: 500 } }
            }
            ApText { kind: "title"; color: ApStyle.pale; text: parent.parent.last ? parent.parent.last.label : "" }
        }
    }
}
