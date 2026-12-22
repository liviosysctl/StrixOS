// The slide of Aperture as it is drawn (Aperture.qml puts it over the screen, ApModel knows what
// it shows), after the investment slides of Aperture Laboratories: a pale cool grey ground that
// grows lighter downward (ApGround), a slate bezel with its notches (ApBezel), in the middle the
// homelab as a building cut open (ApScene), and around it the notes (ApBoard, ApTile, ApContent)
// on their grid (ApGrid.js), each with its first words on a rule. GLaDOS hangs in the upper left
// corner (ApGladosHere) over her own note with the line to ask her (ApVoiceNote); what she answers
// opens there on a card (ApAnswer). Who of the staff speaks or brings an alert hangs over the
// building (ApHanger), what is said is written across the foot (ApCaption). The right column is
// the margin of the slide: the mark of the house, the day and this machine, and at its foot the
// title (ApTitleBlock); what the stage builds stands there too (ApRail). The keys of the slide
// are stamped into the bezel (ApFoot), and the first words of a note open its detail, a slide of
// its own (ApDetail).
//
// This file says where all of them stand and how they make room for each other.
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: sheet

    /// The model (ApModel)
    required property var ap
    /// The name of this machine, for the legal line and the name at the foot
    property string machine: ""
    /// The QML files of the figures in three dimensions, or nothing: GLaDOS (ApGlados), the core
    /// that brings alerts (ApCore3D), the turret on the conveyor, and the claw of the game that
    /// carries a turret down when the turrets speak (ApClaw3D)
    property string gladosModel: ""
    property string coreModel: ""
    property string turretModel: ""
    property string clawModel: ""
    /// The sheet has come all the way down (Aperture sets it while it travels)
    property bool arrived: true
    signal closeRequested()
    /// The panel of a machine (ApPanel): its `name` opens it
    property alias control: control

    /// The line to ask her takes the keyboard; what lies over it goes away
    function ask() {
        sheet.ap.expanded = ""
        // Her answer stands where the line is: asking again puts it away
        if (sheet.ap.reply !== "" && sheet.ap.pending.length === 0) sheet.ap.reply = ""
        voice.ask()
    }
    /// The turret rides past on the conveyor now
    function ride() { scene.rideNow() }
    /// Escape: one step back; false when there is nothing left but to leave
    function back() {
        if (control.back()) return true
        if (sheet.ap.expanded !== "") { sheet.ap.expanded = ""; return true }
        if (sheet.ap.editing) { sheet.ap.editing = false; return true }
        return false
    }

    readonly property real u: height / 1080
    // Not from the first moments of a window, when it has hardly any height yet
    Binding { target: ApStyle; property: "u"; value: sheet.u; when: sheet.height > 200 }
    /// The slide stands inside its frame
    readonly property real edge: ApStyle.px(40)
    readonly property real footH: ApStyle.px(70)
    /// Where a title block ends
    readonly property real titleFoot: height - frame.thick - ApStyle.px(14)
    // The note of the staff shows the core itself where its figure is there
    Binding { target: sheet.ap; property: "coreModel"; value: sheet.coreModel }

    // ------------------------------------------------------------------ The grid
    // One grid for the whole slide (ApGrid.js): twelve columns and eight rows inside the frame,
    // the same gutter between any two cells. Everything that stands on the slide stands on it:
    // its upper left corner on a cross, its size in whole cells, so any two things are one
    // gutter apart. It is seen while the notes are arranged (ApSeams).
    readonly property int gridRows: 8
    readonly property var grid: Grid.geometry(edge, edge, Math.max(1, width - 2 * edge), Math.max(1, height - edge - footH),
        sheet.ap.columns, gridRows, Math.round(24 * u))
    /// The rectangle of w × h cells from cell (x, y), on the slide
    function cells(x, y, w, h) { return Grid.rect(sheet.grid, x, y, w, h) }
    /// The places of the slide's own things, in cells. GLaDOS and the core hang from the ceiling
    /// down into theirs; her own note stands in the row under her (`voice`), and what she
    /// answers opens there and takes the rows it needs (`answer`); the cards of the stage stand
    /// in theirs while they are there, and the notes under them step back.
    ///
    /// Words begin on four edges and nowhere else: the first lines of the columns 0, 3, 6 and 9
    /// (`inset` inside them). The left column is what is asked of him, under GLaDOS; the right
    /// one the margin the slides have, with the mark, the day, this machine and the title one
    /// under the other; between them the building, with what is wrong with it straight over it.
    /// The building has no place of its own: it takes what the notes leave (`house` below).
    readonly property var regions: ({
        glados: { x: 0, y: 0, w: 2, h: 4 },
        voice: { x: 0, y: 3, w: 3, h: 1 },
        hanger: { x: 6, y: 0, w: 3, h: 2 },
        mark: { x: 9, y: 0, w: 3, h: 1 },
        stage: { x: 9, y: 1, w: 3, h: 6 },
        answer: { x: 0, y: 3, w: 3, h: 5 },
        title: { x: 9, y: 7, w: 3, h: 1 }
    })
    /// How far inside its cells everything written stands
    readonly property real inset: ApStyle.px(14)
    function region(name) { const r = sheet.regions[name]; return sheet.cells(r.x, r.y, r.w, r.h) }
    /// The cells the notes may not take: where GLaDOS and the core hang, her note, and the title
    readonly property var blocked: [sheet.regions.glados, sheet.regions.voice, sheet.regions.hanger, sheet.regions.mark, sheet.regions.title]

    // ------------------------------------------------------------------ The building's place
    // The building takes what the notes leave and draws itself to fit (ApGrid.house): of every
    // way to draw it on the free cells, the largest, and of those about as large the one nearest
    // the middle. Notes may stand in the empty corners of its picture, never on it. Besides the
    // notes it keeps off where GLaDOS and the core hang, the title, and the column where the
    // stage builds its cards, and her note. It asks one thing of the notes: no move and no size
    // that leaves it smaller than three fifths of what it is on the empty slide.
    readonly property var houseKeep: [sheet.regions.glados, sheet.regions.hanger, sheet.regions.mark, sheet.regions.title, sheet.regions.stage, sheet.regions.voice]
    readonly property real houseLeast: {
        const open = Grid.house(sheet.grid, [], scene.buildings, { keep: sheet.houseKeep })
        return open ? open.k * 0.6 : 0
    }
    Binding {
        target: sheet.ap
        property: "slide"
        value: ({ blocked: sheet.blocked, rows: sheet.gridRows, fixed: sheet.blocked,
            house: { grid: sheet.grid, buildings: scene.buildings, keep: sheet.houseKeep, least: sheet.houseLeast } })
    }
    /// Where the building stands among the notes as they stand, { x, y, w, h, part, rows } in
    /// cells; where it has no room at all, where it would stand on the empty slide
    function houseOf(layout) {
        return Grid.house(sheet.grid, layout || [], scene.buildings, { keep: sheet.houseKeep })
            || Grid.house(sheet.grid, [], scene.buildings, { keep: sheet.houseKeep })
    }
    readonly property var house: sheet.houseOf(sheet.ap.shown)
    /// Its rectangle on the slide: the block it is fitted to, made smaller around its middle by
    /// the part of the scale it is drawn at, so the building fills it as ApScene fills its item
    function houseRect(h) {
        if (!h) return sheet.cells(2, 1, 7, 6)
        const r = sheet.cells(h.x, h.y, h.w, h.h)
        if (!h.part || h.part >= 1) return r
        const b = scene.buildings.find(o => o.rows === h.rows)
        if (!b) return r
        const k = Grid.fit(b, r, h.part).k
        const w = k * (b.right - b.left + 1), hh = k * (b.bottom - b.top + 0.4)
        return Qt.rect(r.x + (r.width - w) / 2, r.y + (r.height - hh) / 2, w, hh)
    }
    /// Where the building is on its way to while a note is held or after the notes moved: where
    /// it will stand among the notes as they are about to stand, drawn as it is drawn now
    /// (its rows as they are) and fitted into its place there
    readonly property var houseNext: sheet.ap.preview ? sheet.houseOf(sheet.ap.preview) : sheet.house
    readonly property var houseSeen: {
        const r = sheet.houseRect(sheet.houseNext)
        const f = scene.fitIn(r.width, r.height)
        return { k: f.k, x: r.x + f.ox, y: r.y + f.oy }
    }
    /// The scale and origin it is seen at, on its way: the picture of the building as it is
    /// drawn now is scaled and moved there (ApScene draws it anew only where it stands), so the
    /// building glides to its next place without being drawn anew on the way
    property real seenK: houseSeen.k
    property real seenX: houseSeen.x
    property real seenY: houseSeen.y
    /// It glides while the notes are arranged, and for a moment when tidying or GLaDOS moved them
    readonly property bool houseGlides: sheet.ap.editing || houseGlide.running
    Timer { id: houseGlide; interval: 400 }
    Behavior on seenK { enabled: sheet.houseGlides; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    Behavior on seenX { enabled: sheet.houseGlides; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    Behavior on seenY { enabled: sheet.houseGlides; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

    // ------------------------------------------------------------------ Who takes which place
    /// The rectangle of a note on the slide as it stands now, or null
    function rectOf(id) { const t = board.find(id); return t ? board.rectOf(t) : null }
    /// The corners of what has just landed light up on their crosses
    function land(r, delay) { seams.light(r, delay || 0) }
    Connections {
        target: sheet.ap
        // What GLaDOS arranged, or tidying put back, lands when its glide is over
        function onArranged(id) {
            houseGlide.restart()
            const t = sheet.ap.shown.find(o => o.id === id)
            if (t) sheet.land(sheet.cells(t.x, t.y, t.w, t.h), 240)
        }
        // The line to ask her has the keyboard, unless a detail lies over it
        function onExpandedChanged() { if (sheet.ap.expanded !== "") sheet.forceActiveFocus(); else if (sheet.ap.open) voice.ask() }
        // The sheet comes down with all who hang in it, and goes up with them: the hydraulics
        // are heard once for them together
        function onOpenChanged() {
            ApStage.sound(sheet.ap.open ? "lower" : "raise")
            hanger.arriving = sheet.ap.open
            if (sheet.ap.open) settled.restart()
        }
    }
    Timer { id: settled; interval: 1600; onTriggered: hanger.arriving = false }
    Binding { target: ApStage; property: "sheetUp"; value: sheet.ap.open }
    // What the stage is about to show is on the slide, not under a detail
    Connections {
        target: ApStage
        function onSheetWanted() { sheet.ap.expanded = "" }
    }

    /// What stands on the slide where a note at a machine of the building may not go: every
    /// note and card that is shown, the answer, the caption, the regions of who hangs in it and
    /// of the greeting
    readonly property var taken: {
        const out = [], add = r => out.push({ x: r.x, y: r.y, width: r.width, height: r.height })
        for (let i = 0; i < board.count; i++) {
            const t = board.itemAt(i)
            if (t && !t.yields) add(Qt.rect(t.spot.x, t.spot.y - board.scrolled, t.spot.width, t.spot.height))
        }
        if (rail.up) add(rail.takes)
        if (answer.shows) add(answer.card)
        if (caption.up || ApStage.playing) add(caption.home)
        for (const name of ["glados", "hanger", "mark", "title"]) add(sheet.region(name))
        return out
    }
    /// What stands where on the slide, in pixels, for whoever checks it against the grid (the
    /// rig does): [{ name, x, y, width, height, on }], `on` false for what hangs from the
    /// ceiling or is drawn by its own rules (then only its region counts), and the outline of
    /// the building
    function placed() {
        const out = []
        const add = (name, r, on) => out.push({ name: name, x: Math.round(r.x), y: Math.round(r.y), width: Math.round(r.width), height: Math.round(r.height), on: on !== false })
        const itself = o => Qt.rect(o.x, o.y, o.width, o.height)
        for (let i = 0; i < board.count; i++) {
            const t = board.itemAt(i)
            if (t && t.opacity > 0.5) add("tile:" + t.tileId, board.rectOf(t))
        }
        for (const c of rail.children)
            if (c.card !== undefined && c.visible) add("card:" + c.card.id + (c.folded ? ":folded" : ""), Qt.rect(rail.x + c.x, rail.y + c.y, c.width, c.height))
        if (answer.shows) add("answer", answer.card)
        if (caption.up) add("caption", Qt.rect(caption.x, caption.home.y, caption.width, caption.height))
        add("voice", Qt.rect(voice.x, voice.y, voice.width, voice.tall))
        add("title", itself(titled))
        const ask = voice.line.mapToItem(sheet, 0, 0)
        add("ask", Qt.rect(ask.x, ask.y, voice.line.width, voice.line.height), false)
        add("glados", glados.region)
        add("hanger", hanger.home)
        if (hanger.note.on) add("note", Qt.rect(hanger.x + hanger.note.x, hanger.y + hanger.note.y, hanger.note.width, hanger.note.height))
        add("building", itself(scene))
        add("mark", itself(house), false)
        add("foot", Qt.rect(foot.x, foot.y, foot.used, foot.height), false)
        if (detail.value > 0.99) add("detail", detail.area, false)
        for (const n of scene.notes) add(n.name, n.r, false)
        const p = scene.plan, plan = []
        if (p && p.rooms.length > 0)
            for (const u of [0, p.maxU]) for (const v of [0, p.maxV]) for (const z of [-scene.baseH, scene.wallH]) {
                const at = scene.at(u, v, z)
                plan.push({ x: scene.x + at.x, y: scene.y + at.y })
            }
        return { grid: sheet.grid, things: out, outline: scene.outline, plan: Grid.hull(plan), blocked: sheet.blocked, house: sheet.house }
    }

    // ------------------------------------------------------------------ The slide
    ApGround { anchors.fill: parent }
    // A press on the slide takes the keyboard from a field; nothing goes through it
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: { control.name = ""; sheet.forceActiveFocus() } onWheel: wheel => wheel.accepted = true }
    HoverHandler { id: pointer }

    /// The slide itself: what a detail covers. It is not drawn while one lies over it
    Item {
        id: slide
        anchors.fill: parent
        visible: detail.value < 1

        ApSeams { id: seams; anchors.fill: parent; sheet: sheet; scrolled: board.scrolledRows }
        // The mark of the house at the head of the margin, as on the slides, on the edge the notes
        // under it begin on: GLaDOS hangs in the upper left, so the margin is on the right
        ApMark {
            id: house
            readonly property var home: sheet.region("mark")
            x: home.x + sheet.inset
            y: home.y + sheet.inset
            height: Math.min(ApStyle.px(74), (home.width - 2 * sheet.inset) / 4)
            width: implicitWidth
        }
        // The building stands where the notes leave it room (`house` above) and draws itself as
        // large as that holds, in the middle of it, in as many rows as the place suits. Its
        // outline (the base, the floor and the walls as they fall on the slide) is what the notes
        // keep clear
        ApScene {
            id: scene
            // The test chamber's own sounds, from the game: the gun, the portals, the button, a landing
            onSounded: name => ApStage.sound(name === "press" || name === "land" ? name : "portal-" + name)
            readonly property rect home: sheet.houseRect(sheet.house)
            x: home.x
            y: home.y
            width: home.width
            height: home.height
            rows: sheet.house ? sheet.house.rows : 0
            // On its way to its next place it is the picture of where it is, scaled and moved
            transform: [
                Scale { origin.x: scene.plan.ox; origin.y: scene.plan.oy; xScale: sheet.seenK / scene.plan.k; yScale: sheet.seenK / scene.plan.k },
                Translate { x: sheet.seenX - scene.x - scene.plan.ox; y: sheet.seenY - scene.y - scene.plan.oy }
            ]
            readonly property var outline: scene.arrangement ? scene.arrangement.outline.map(p => ({ x: scene.x + scene.plan.ox + p.x * scene.plan.k, y: scene.y + scene.plan.oy + p.y * scene.plan.k })) : []
            ap: sheet.ap
            machine: sheet.machine
            told: hanger.machine
            chosen: control.name
            onOpened: name => { sheet.ap.editing = false; control.name = name }
            onMissed: { control.name = ""; sheet.forceActiveFocus() }
            // While a note is carried over it, the building does not answer the pointer
            quiet: sheet.ap.held !== ""
            grid: sheet.grid
            taken: sheet.taken
            bounds: Qt.rect(sheet.grid.left, sheet.grid.top, sheet.grid.width, sheet.grid.height)
            turretModel: sheet.turretModel
            live: sheet.ap.open
            // The hatch shuts over the turret that fell in
            onDropped: ApStage.sound("place")
            // The leaders begin where the notes say; none while they are arranged
            leaders: {
                const out = []
                if (sheet.ap.editing) return out
                for (let i = 0; i < board.count; i++) {
                    const t = board.itemAt(i)
                    if (t && t.leads && !t.yields) { const r = board.rectOf(t); out.push({ kind: t.spec.kind, x: r.x + t.anchor.x, y: r.y + t.anchor.y, to: r.x + t.anchor.x + t.ledge }) }
                }
                // What is wrong with a machine, from the core's note over the building down to it
                if (hanger.machine !== "") out.push({ kind: "alert", x: hanger.x + hanger.rule.x, y: hanger.y + hanger.rule.y, to: hanger.x + hanger.rule.x + hanger.rule.width })
                return out
            }
        }
        ApBoard {
            id: board
            anchors.fill: parent
            sheet: sheet
            over: [rail.up ? rail.takes : null, caption.up || ApStage.playing ? caption.home : null].filter(r => r !== null)
            card: answer.shows ? answer.card : null
        }
    }
    ApDetail { id: detail; anchors.fill: parent; z: 20; sheet: sheet }
    ApBezel { id: frame; anchors.fill: parent; z: 21 }

    // ------------------------------------------------------------------ What stands before it
    // GLaDOS's note, what she answers and the title of the slide: over the notes, since her
    // answer stands on them, and gone while a detail lies over the slide
    Item {
        id: head
        anchors.fill: parent
        z: 22
        enabled: sheet.ap.expanded === ""
        opacity: 1 - detail.value
        visible: opacity > 0

        ApVoiceNote {
            id: voice
            readonly property var home: sheet.region("voice")
            ap: sheet.ap
            x: home.x + sheet.inset
            y: home.y
            width: home.width - 2 * sheet.inset
            height: home.height
            // It gives way to what she answers
            opacity: answer.shows ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        // The leader from her note, or what opens in its place, up to her
        Item {
            id: toHer
            readonly property real to: glados.chin.y + ApStyle.px(8)
            readonly property real from: (answer.shows ? answer.y : voice.y) - ApStyle.px(6)
            visible: sheet.ap.open && from - to > ApStyle.px(8)
            x: Math.max(voice.x + ApStyle.px(24), Math.min(voice.x + voice.width - ApStyle.px(24), glados.chin.x))
            y: to
            Rectangle { x: -width / 2; width: ApStyle.leader; height: toHer.from - toHer.to; antialiasing: true; color: ApStyle.rule }
            Rectangle { x: -width / 2; y: -height / 2; width: ApStyle.dot; height: width; radius: width / 2; color: ApStyle.rule }
        }
        ApAnswer {
            id: answer
            readonly property var home: sheet.region("answer")
            /// What it takes of the slide while it shows
            readonly property rect card: Qt.rect(x, y, width, height)
            ap: sheet.ap
            x: home.x
            y: home.y
            width: home.width
            most: home.height
        }
        ApTitleBlock {
            id: titled
            readonly property var home: sheet.region("title")
            x: home.x + sheet.inset
            width: home.width - 2 * sheet.inset
            y: sheet.titleFoot - height
            margin: true
            title: "Domestic Computing\nEnrichment Initiative"
            legal: "© " + new Date().getFullYear() + " Aperture Science dba Aperture Laboratories."
            name: sheet.machine !== "" ? sheet.machine : "APERTURE"
        }
    }
    ApRail {
        id: rail
        sheet: sheet
        rows: sheet.regions.stage.h
        opacity: 1 - detail.value
        visible: opacity > 0
    }
    ApHanger {
        id: hanger
        sheet: sheet
        pointerAt: pointer.point.position
        pointerThere: pointer.hovered
        away: sheet.ap.expanded !== ""
    }
    ApGladosHere {
        id: glados
        z: 27
        sheet: sheet
        model: sheet.gladosModel
        pointerAt: pointer.point.position
        pointerThere: pointer.hovered
        // What she does by hand she watches: her eye follows her own pointer
        watched: hand.wanted || hand.moving ? Qt.point(hand.tipX, hand.tipY) : null
        listens: hanger.spoken !== null && ApStage.speaking && hanger.down > 0.5
        written: voice.writing
        answers: answer.shows
        asks: answer.asks
        away: sheet.ap.expanded !== ""
        onTapped: sheet.ask()
    }
    // She nods when she has something to say
    Connections {
        target: sheet.ap
        function onReplyChanged() { if (sheet.ap.reply !== "") glados.nod() }
    }

    // The panel of a machine, beside its box: what can be done to a container of Incus
    ApPanel {
        id: control
        z: 30
        readonly property var seat: name !== "" ? scene.seatOf(name) : null
        box: {
            if (!seat) return Qt.rect(0, 0, 0, 0)
            const top = scene.at(seat.u + 0.5, seat.v + 0.5, 1), l = scene.at(seat.u, seat.v + 1, 0), r = scene.at(seat.u + 1, seat.v, 0), foot = scene.at(seat.u + 1, seat.v + 1, 0)
            return Qt.rect(scene.x + l.x, scene.y + top.y, r.x - l.x, foot.y - top.y)
        }
        room: Qt.rect(sheet.grid.left, sheet.grid.top, sheet.grid.width, sheet.grid.height)
        onClosed: { name = ""; sheet.forceActiveFocus() }
        onWindowed: { name = ""; sheet.closeRequested() }
    }
    Connections {
        target: sheet.ap
        function onOpenChanged() { if (!sheet.ap.open) control.name = "" }
        function onExpandedChanged() { if (sheet.ap.expanded !== "") control.name = "" }
        function onEditingChanged() { if (sheet.ap.editing) control.name = "" }
    }
    // What was done shows in the building as soon as the hub knows it
    Connections { target: ApInstances; function onDone(what, name, error) { if (error === "" && sheet.ap.asks) sheet.ap.load() } }

    // What is spoken, written while it is spoken: across the foot of the slide, over everything
    ApCaption {
        id: caption
        readonly property var spoken: ApStage.caption
        property var kept: null
        onSpokenChanged: if (spoken) kept = spoken
        // Only once the sheet has come all the way down: until then the desktop's plate goes up
        readonly property bool up: spoken !== null && sheet.ap.open && sheet.arrived
        z: 28
        // On the last rows of the grid between the notes at the left and the title, so that
        // neither is covered while someone speaks; it rises into its cells from below
        readonly property int rows: Grid.rowsFor(sheet.grid, implicitHeight)
        readonly property var home: sheet.cells(sheet.regions.answer.w, sheet.gridRows - rows, sheet.regions.title.x - sheet.regions.answer.w, rows)
        x: home.x
        width: home.width
        height: home.height
        y: home.y + (up ? 0 : ApStyle.px(60))
        opacity: up ? 1 : 0
        visible: opacity > 0.01
        Behavior on y { NumberAnimation { duration: 420; easing.type: Easing.OutQuad } }
        Behavior on opacity { NumberAnimation { duration: 220 } }
        who: kept ? (sheet.ap.names[kept.who] || kept.who) : ""
        tint: ApStyle.eye(kept ? kept.who : "glados")
        text: kept ? kept.text : ""
        typed: ApStage.typed
        speaking: ApStage.speaking
    }
    ApFoot {
        id: foot
        z: 31
        ap: sheet.ap
        x: ApStyle.px(60)
        y: sheet.height - frame.band
        width: sheet.width * 0.5
        height: frame.band
        onCloseRequested: sheet.closeRequested()
    }

    // GLaDOS's own pointer: what the stage marks, starts or moves, she does with it
    // (ApStage.hand, ApCursor)
    ApCursor {
        id: hand
        z: 40
        readonly property var aim: ApStage.hand
        /// Where the thing she wants is on the sheet, or null when it is not there
        readonly property var spot: {
            if (!aim) return null
            const at = aim.at
            if (at.startsWith("machine:")) {
                const p = scene.spot(at.slice(8))
                return p ? Qt.point(scene.x + p.x, scene.y + p.y) : null
            }
            if (at === "belt") return Qt.point(scene.x + scene.beltStart.x, scene.y + scene.beltStart.y)
            if (at === "load") return Qt.point(scene.x + scene.loadSpot.x, scene.y + scene.loadSpot.y)
            if (at === "cards") return Qt.point(rail.x - ApStyle.px(6), rail.y + ApStyle.px(34))
            const t = at.startsWith("tile:") ? board.findKind(at.slice(5)) : null
            if (!t) return null
            const r = board.rectOf(t)
            return Qt.point(r.x + r.width * 0.3, r.y + ApStyle.px(26))
        }
        // It comes out of her head
        home: Qt.point(glados.x + glados.width * 0.6, glados.y + glados.height * 0.62)
        to: spot || home
        wanted: sheet.ap.open && spot !== null && sheet.ap.expanded === ""
        Connections { target: ApStage; function onPressedChanged() { hand.press() } }
    }
}
