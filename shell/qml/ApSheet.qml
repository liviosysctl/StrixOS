// The slide of Aperture as it is drawn (Aperture.qml puts it over the screen, ApModel knows what
// it shows), after the investment slides of Aperture Laboratories: a pale cool grey ground that
// grows lighter downward, a light frame with its notches, in the middle the homelab as a building
// cut open (ApScene), and around it the notes (ApTile, ApContent) on their grid, written as the
// slides write theirs, with a leader to what they are about. GLaDOS hangs in the upper left
// corner (ApGlados); the title of the slide, at its lower right, is what she says first, with
// the line to ask her. At the foot, small, the lamp of GLaDOS and the keys to arrange and to
// leave. What GLaDOS answers stands on smoked glass over the title; what waits for a yes is a
// form with two keys. The first words of a note open its detail over the slide.
import QtQuick
import QtQuick.Effects
import Aperture
import "ApGrid.js" as Grid

Item {
    id: sheet

    /// The model (ApModel)
    required property var ap
    /// The name of this machine, for the strip at the foot
    property string machine: ""
    signal closeRequested()

    /// The field takes the keyboard
    function ask() { field.forceActiveFocus() }
    /// Escape: one step back; false when there is nothing left but to leave
    /// The turret rides past on the conveyor now
    function ride() { scene.rideNow() }
    function back() {
        if (sheet.ap.expanded !== "") { sheet.ap.expanded = ""; return true }
        if (sheet.ap.editing) { sheet.ap.editing = false; return true }
        return false
    }

    readonly property real u: height / 1080
    Binding { target: ApStyle; property: "u"; value: sheet.u; when: sheet.height > 0 }
    /// The slide stands inside its frame
    readonly property real edge: ApStyle.px(40)
    readonly property real footH: ApStyle.px(70)

    // ------------------------------------------------------------------ The grid
    // One grid for the whole slide (ApGrid.js): twelve columns and eight rows inside the frame,
    // the same gutter between any two cells. Everything that stands on the slide stands on it:
    // its upper left corner on a cross, its size in whole cells, so any two things are one
    // gutter apart. Its crosses are drawn on the ground of the slide (`marks` below).
    readonly property int gridRows: 8
    /// The sheet has come all the way down (Aperture sets it while it travels)
    property bool arrived: true
    readonly property var grid: Grid.geometry(edge, edge, Math.max(1, width - 2 * edge), Math.max(1, height - edge - footH),
        sheet.ap.columns, gridRows, Math.round(24 * u))
    /// The rectangle of w × h cells from cell (x, y), on the slide
    function cells(x, y, w, h) { return Grid.rect(sheet.grid, x, y, w, h) }
    /// The places of the slide's own things, in cells. GLaDOS and the core hang from the ceiling
    /// down into theirs; the cards of the stage and what GLaDOS answers stand in theirs while
    /// they are there, and the notes under them step back. The building has no place of its own:
    /// it takes what the notes leave (`house` below).
    readonly property var regions: ({
        glados: { x: 0, y: 0, w: 2, h: 4 },
        hanger: { x: 9, y: 0, w: 3, h: 2 },
        stage: { x: 9, y: 2, w: 3, h: 4 },
        answer: { x: 0, y: 4, w: 3, h: 4 },
        title: { x: 9, y: 6, w: 3, h: 2 }
    })
    function region(name) { const r = sheet.regions[name]; return sheet.cells(r.x, r.y, r.w, r.h) }
    /// The cells the notes may not take: where GLaDOS and the core hang, and the title
    readonly property var blocked: [sheet.regions.glados, sheet.regions.hanger, sheet.regions.title]

    // ------------------------------------------------------------------ The building's place
    // The building takes what the notes leave and draws itself to fit (ApGrid.house): of every
    // way to draw it on the free cells, the largest, and of those about as large the one nearest
    // the middle. Notes may stand in the empty corners of its picture, never on it. Besides the
    // notes it keeps off where GLaDOS and the core hang, the title, and the column where the
    // stage builds its cards. It asks one thing of the notes: no move and no size that leaves it
    // smaller than three fifths of what it is on the empty slide.
    readonly property var houseKeep: [sheet.regions.glados, sheet.regions.hanger, sheet.regions.title, sheet.regions.stage]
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
    /// Where the grid is felt: the corners of what has just landed light up on their crosses
    signal landed(var rect, int delay)
    function land(r, delay) { sheet.landed(r, delay || 0) }
    // What GLaDOS arranged, or tidying put back, lands when its glide is over
    Connections {
        target: sheet.ap
        function onArranged(id) {
            houseGlide.restart()
            const t = sheet.ap.shown.find(o => o.id === id)
            if (t) sheet.land(sheet.cells(t.x, t.y, t.w, t.h), 240)
        }
    }

    /// What stands where on the slide, in pixels, for whoever checks it against the grid (the
    /// rig does): [{ name, x, y, width, height, on }], `on` false for what hangs from the
    /// ceiling or is drawn by its own rules (then only its region counts), and the outline of
    /// the building
    /// The cells what is held is over right now, { x, y, w, h }: where the pointer has carried
    /// it, whether it can stand there or not. A frame shows them, and each time they change (it
    /// enters another cell or takes another size) a tick is heard, never more than one in 70 ms:
    /// the grid is felt under the hand at every cell, not only where a note may land
    property var wanted: null
    property double lastTick: 0
    function reach(next) {
        const was = sheet.wanted
        sheet.wanted = next
        if (!was || (was.x === next.x && was.y === next.y && was.w === next.w && was.h === next.h)) return
        const t = Date.now()
        if (t - sheet.lastTick < 70) return
        sheet.lastTick = t
        ApStage.sound("tick")
    }
    /// What is held goes to the place it would land
    function step(next) { sheet.ap.preview = next }

    /// What stands on the slide where a note at a machine of the building may not go: every
    /// note and card that is shown, the answer, the caption, the regions of who hangs in it and
    /// of the greeting
    readonly property var taken: {
        const out = []
        const add = r => out.push({ x: r.x, y: r.y, width: r.width, height: r.height })
        const seen = [tiles.count, sheet.ap.shown, sheet.ap.preview, scroller.contentY]
        for (let i = 0; i < tiles.count; i++) {
            const t = tiles.itemAt(i)
            if (t && !t.yields) add(Qt.rect(t.spot.x, t.spot.y - scroller.contentY, t.spot.width, t.spot.height))
        }
        if (rail.up) add(rail.home)
        if (callout.shows) add(callout.home)
        if (caption.up || ApStage.playing) add(caption.home)
        add(sheet.region("glados"))
        add(sheet.region("hanger"))
        add(sheet.region("title"))
        return out
    }

    function placed() {
        const out = []
        const add = (name, r, on) => out.push({ name: name, x: Math.round(r.x), y: Math.round(r.y), width: Math.round(r.width), height: Math.round(r.height), on: on !== false })
        for (let i = 0; i < tiles.count; i++) {
            const t = tiles.itemAt(i)
            if (t && t.opacity > 0.5) add("tile:" + t.tileId, Qt.rect(scroller.x + t.x, scroller.y + t.y - scroller.contentY, t.width, t.height))
        }
        for (let i = 0; i < rail.children.length; i++) {
            const c = rail.children[i]
            if (c.card !== undefined && c.visible) add("card:" + c.card.id + (c.folded ? ":folded" : ""), Qt.rect(rail.x + c.x, rail.y + c.y, c.width, c.height))
        }
        if (callout.shows) add("answer", Qt.rect(callout.x, callout.y, callout.width, callout.height))
        if (caption.up) add("caption", Qt.rect(caption.x, caption.home.y, caption.width, caption.height))
        add("title", Qt.rect(voice.x, voice.y, voice.width, voice.height))
        add("ask", Qt.rect(voice.x, voice.y + askLine.y, askLine.width, askLine.height), false)
        add("glados", glados.region)
        add("hanger", hanger.home)
        if (tag.on) add("note", Qt.rect(hanger.x + tag.x, hanger.y + tag.y, tag.width, tag.height))
        add("building", Qt.rect(scene.x, scene.y, scene.width, scene.height))
        add("mark", Qt.rect(house.x, house.y, house.width, house.height), false)
        add("foot", Qt.rect(foot.x, foot.y, keys.x + keys.width, foot.height), false)
        if (detailLayer.value > 0.99) add("detail", detailLayer.to)
        for (const n of scene.notes) add(n.name, n.r, false)
        const p = scene.plan, plan = []
        if (p && p.rooms.length > 0)
            for (const u of [0, p.maxU]) for (const v of [0, p.maxV]) for (const z of [-scene.baseH, scene.wallH]) {
                const at = scene.at(u, v, z)
                plan.push({ x: scene.x + at.x, y: scene.y + at.y })
            }
        return { grid: sheet.grid, things: out, outline: scene.outline, plan: Grid.hull(plan), blocked: sheet.blocked, house: sheet.house }
    }

    /// The QML file of GLaDOS's figure in three dimensions, or nothing (ApGlados)
    property string gladosModel: ""
    /// The same for the core that brings alerts (ApCore3D) and the turret on the conveyor
    property string coreModel: ""
    property string turretModel: ""
    /// The claw of the game that carries a turret down when the turrets speak (ApClaw3D)
    property string clawModel: ""

    readonly property date now: ap.now
    // The note of the staff shows the core itself where its figure is there
    Binding { target: sheet.ap; property: "coreModel"; value: sheet.coreModel }

    // ------------------------------------------------------------------ The slide and its frame
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: ApStyle.slideTop }
            GradientStop { position: 1; color: ApStyle.slideFoot }
        }
    }
    // A press on the slide takes the keyboard from a field; nothing goes through it
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: sheet.forceActiveFocus(); onWheel: wheel => wheel.accepted = true }
    HoverHandler { id: pointer }

    // The grid on the ground of the slide, under everything. While the slide is read it is only
    // felt: a small faint cross where the line of a column meets the line of a row, and only on
    // the empty ground, never through a note, the building, a figure or a plate. When Arrange is
    // pressed every cross shows and its arms grow along their lines until they meet: the grid
    // becomes whole lines with its points marked on them, and shrinks back on Done. What lands
    // lights the crosses that bound its cells, and they fade back; what is held shows its own.
    Item {
        id: marks
        anchors.fill: parent
        readonly property int columns: sheet.grid.columns
        readonly property int rows: sheet.grid.rows
        readonly property real arm: Math.max(3, Math.round(5 * sheet.u))
        readonly property real pen: Math.max(1, Math.round(sheet.u))
        /// 0 while the slide is read, 1 while it is arranged: the arms reach their neighbours
        property real open: sheet.ap.editing ? 1 : 0
        Behavior on open {
            NumberAnimation {
                duration: sheet.ap.editing ? 320 : 240
                easing.type: sheet.ap.editing ? Easing.OutCubic : Easing.InCubic
            }
        }
        /// The cross of the line c and the line r, in pixels of the slide
        function at(c, r) {
            return Qt.point(c >= columns ? sheet.grid.left + sheet.grid.width - pen : Grid.lineX(sheet.grid, c),
                r >= rows ? sheet.grid.top + sheet.grid.height - pen : Grid.lineY(sheet.grid, r))
        }
        /// The four crosses that bound the cells of a rectangle of the slide
        function bounds(r) {
            const c = Grid.column(sheet.grid, r.x), y = Grid.row(sheet.grid, r.y)
            const w = Math.max(1, Math.round((r.width + sheet.grid.gap) / sheet.grid.pitchX))
            const h = Math.max(1, Math.round((r.height + sheet.grid.gap) / sheet.grid.pitchY))
            return [at(c, y), at(c + w, y), at(c, y + h), at(c + w, y + h)]
        }
        /// What a cross at rest keeps clear of, grown by 12 units: every note and plate, who
        /// hangs in the slide, the title, and the building as it is drawn now
        readonly property var clear: {
            const out = sheet.taken.slice()
            const o = scene.outline
            if (o && o.length > 0) {
                const xs = o.map(q => q.x), ys = o.map(q => q.y)
                const x0 = Math.min(...xs), y0 = Math.min(...ys)
                out.push({ x: x0, y: y0, width: Math.max(...xs) - x0, height: Math.max(...ys) - y0 })
            }
            const m = 12 * sheet.u
            return out.map(r => ({ x: r.x - m, y: r.y - m, width: r.width + 2 * m, height: r.height + 2 * m }))
        }
        function free(q) {
            for (const r of clear)
                if (q.x >= r.x && q.x <= r.x + r.width && q.y >= r.y && q.y <= r.y + r.height) return false
            return true
        }
        // A cross: the arm across drawn whole, the arm down in two halves, so no pixel of its
        // middle is drawn twice and goes darker
        component Cross: Item {
            property real across: marks.arm
            property real down: marks.arm
            property color color: ApStyle.hair
            Rectangle { x: -parent.across; y: 0; width: 2 * parent.across + marks.pen; height: marks.pen; color: parent.color }
            Rectangle { x: 0; y: -parent.down; width: marks.pen; height: parent.down; color: parent.color }
            Rectangle { x: 0; y: marks.pen; width: marks.pen; height: parent.down; color: parent.color }
        }
        Repeater {
            model: (marks.columns + 1) * (marks.rows + 1)
            Item {
                id: point
                required property int index
                readonly property point p: marks.at(index % (marks.columns + 1), Math.floor(index / (marks.columns + 1)))
                /// At rest it shows only on the empty ground; while arranging always
                property real shown: marks.free(p) ? 1 : 0
                Behavior on shown { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                readonly property real grow: Math.max(point.shown, Math.min(1, marks.open * 2.6))
                x: p.x
                y: p.y
                // The line: the cross at rest, the arms out to the neighbours while arranging
                Cross {
                    across: marks.arm * point.grow + (sheet.grid.pitchX / 2 - marks.arm) * marks.open
                    down: marks.arm * point.grow + (sheet.grid.pitchY / 2 - marks.arm) * marks.open
                    color: ApStyle.alpha(ApStyle.ink, 0.16 - 0.06 * marks.open)
                }
                // The point on the line, while arranging
                Cross {
                    opacity: marks.open
                    visible: opacity > 0
                    color: ApStyle.alpha(ApStyle.ink, 0.28)
                }
            }
        }
        // The cells of what is held: where it lands when it is let go
        Repeater {
            model: sheet.ap.held !== "" && sheet.ap.preview ? marks.bounds((() => {
                const t = sheet.ap.preview.find(o => o.id === sheet.ap.held)
                return t ? sheet.cells(t.x, t.y - Math.round(scroller.contentY / sheet.grid.pitchY), t.w, t.h) : Qt.rect(0, 0, 0, 0)
            })()) : []
            Cross {
                required property var modelData
                x: modelData.x
                y: modelData.y
                across: marks.arm * 2.2
                down: marks.arm * 2.2
                color: ApStyle.orange
                Behavior on x { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            }
        }
        // What has landed: its crosses flare and settle back
        Component {
            id: flare
            Cross {
                id: one
                property int delay: 0
                property real t: 1
                across: marks.arm * (3.6 - 2.6 * t)
                down: marks.arm * (3.6 - 2.6 * t)
                color: ApStyle.alpha(ApStyle.orange, 1 - t)
                SequentialAnimation {
                    running: true
                    PauseAnimation { duration: one.delay }
                    NumberAnimation { target: one; property: "t"; from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic }
                    ScriptAction { script: one.destroy() }
                }
            }
        }
        Connections {
            target: sheet
            function onLanded(r, delay) { for (const p of marks.bounds(r)) flare.createObject(marks, { x: p.x, y: p.y, delay: delay }) }
        }
    }

    // The frame of the investment slides, light on the ground: a band around the slide, heavy
    // at two corners, thin where it is notched, with rows of small marks in the notches
    Item {
        id: frame
        anchors.fill: parent
        readonly property real inset: ApStyle.px(12)
        readonly property real band: ApStyle.px(11)
        readonly property real heavy: ApStyle.px(20)
        readonly property real thin: ApStyle.px(4)
        readonly property real w: width - 2 * inset
        readonly property real h: height - 2 * inset
        component Bar: Rectangle { color: ApStyle.frame }
        // Along the top: heavy at the left, where GLaDOS hangs, then the band with its notch
        Bar { x: frame.inset; y: frame.inset; width: frame.w * 0.24; height: frame.heavy }
        Bar { x: frame.inset + frame.w * 0.24; y: frame.inset; width: frame.w * 0.08; height: frame.band }
        Bar { x: frame.inset + frame.w * 0.32; y: frame.inset; width: frame.w * 0.3; height: frame.thin }
        Bar { x: frame.inset + frame.w * 0.62; y: frame.inset; width: frame.w * 0.38; height: frame.band }
        // Along the foot: the notch, and heavy at the right
        Bar { x: frame.inset; y: parent.height - frame.inset - height; width: frame.w * 0.36; height: frame.band }
        Bar { x: frame.inset + frame.w * 0.36; y: parent.height - frame.inset - height; width: frame.w * 0.3; height: frame.thin }
        Bar { x: frame.inset + frame.w * 0.66; y: parent.height - frame.inset - height; width: frame.w * 0.1; height: frame.band }
        Bar { x: frame.inset + frame.w * 0.76; y: parent.height - frame.inset - height; width: frame.w * 0.24; height: frame.heavy }
        // Down the sides, between the bands of top and foot
        Bar { x: frame.inset; y: frame.inset + frame.heavy; width: frame.heavy; height: frame.h * 0.16 }
        Bar { x: frame.inset; y: frame.inset + frame.heavy + frame.h * 0.16; width: frame.band; height: frame.h * 0.28 - frame.heavy }
        Bar { x: frame.inset; y: frame.inset + frame.h * 0.44; width: frame.thin; height: frame.h * 0.1 }
        Bar { x: frame.inset; y: frame.inset + frame.h * 0.54; width: frame.band; height: frame.h * 0.46 - frame.band }
        Bar { x: parent.width - frame.inset - width; y: frame.inset + frame.band; width: frame.band; height: frame.h * 0.48 - frame.band }
        Bar { x: parent.width - frame.inset - width; y: frame.inset + frame.h * 0.48; width: frame.thin; height: frame.h * 0.1 }
        Bar { x: parent.width - frame.inset - width; y: frame.inset + frame.h * 0.58; width: frame.band; height: frame.h * 0.26 }
        Bar { x: parent.width - frame.inset - width; y: frame.inset + frame.h * 0.84; width: frame.heavy; height: frame.h * 0.16 - frame.heavy }
        // The marks in the notches
        Repeater {
            model: Math.floor(frame.w * 0.3 / ApStyle.px(15))
            Item {
                required property int index
                Bar { x: frame.inset + frame.w * 0.32 + ApStyle.px(6) + index * ApStyle.px(15); y: frame.inset + ApStyle.px(8); width: ApStyle.px(8); height: ApStyle.px(4); opacity: index % 5 === 4 ? 0 : 1 }
                Bar { x: frame.inset + frame.w * 0.36 + ApStyle.px(6) + index * ApStyle.px(15); y: sheet.height - frame.inset - ApStyle.px(12); width: ApStyle.px(8); height: ApStyle.px(4); opacity: index % 4 === 3 ? 0 : 1 }
            }
        }
        Repeater {
            model: 3
            Item {
                required property int index
                Bar { x: frame.inset + ApStyle.px(8); y: frame.inset + frame.h * (0.46 + index * 0.03); width: ApStyle.px(10); height: ApStyle.px(4) }
                Bar { x: sheet.width - frame.inset - ApStyle.px(18); y: frame.inset + frame.h * (0.5 + index * 0.03); width: ApStyle.px(10); height: ApStyle.px(4) }
            }
        }
    }

    // The mark of the house, where the slides have theirs
    // On the grid: its top on the first row, its end on the last column's
    Row {
        id: house
        anchors { right: parent.right; rightMargin: sheet.width - sheet.grid.left - sheet.grid.width; top: parent.top; topMargin: sheet.grid.top }
        spacing: ApStyle.px(12)
        Symbol { anchors.verticalCenter: parent.verticalCenter; name: "aperture"; size: ApStyle.px(58); stroke: 1.7; color: ApStyle.ink }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: -ApStyle.px(3)
            ApText { id: mark; kind: "display"; size: 38; font.italic: false; font.weight: Font.ExtraBold; font.letterSpacing: ApStyle.px(2.4); elide: Text.ElideNone; text: "APERTURE" }
            ApText { kind: "small"; font.weight: Font.Medium; font.letterSpacing: ApStyle.px(13.3); elide: Text.ElideNone; text: "HOMELAB" }
        }
    }

    // ------------------------------------------------------------------ The drawing
    // The building stands where the notes leave it room (`house` above) and draws itself as
    // large as that holds, in the middle of it, in as many rows as the place suits. Its outline
    // (the base, the floor and the walls as they fall on the slide) is what the notes keep clear.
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
            for (let i = 0; i < tiles.count; i++) {
                const t = tiles.itemAt(i)
                if (t && t.leads && !t.yields) out.push({ kind: t.spec.kind, x: scroller.x + t.x + t.anchor.x, y: scroller.y + board.y + t.y + t.anchor.y - scroller.contentY })
            }
            return out
        }
    }

    // The sheet comes down with all who hang in it, and goes up with them: the hydraulics are
    // heard once for them together
    property bool arriving: false
    Timer { id: settled; interval: 600; onTriggered: sheet.arriving = false }
    Connections {
        target: sheet.ap
        function onOpenChanged() {
            ApStage.sound(sheet.ap.open ? "lower" : "raise")
            sheet.arriving = sheet.ap.open
            if (sheet.ap.open) settled.restart()
        }
    }
    Binding { target: ApStage; property: "sheetUp"; value: sheet.ap.open }

    // Who speaks besides GLaDOS hangs at the top right: the loudspeaker of the house, or the
    // model Livio put there (ApCore3D). Every voice is a figure of its own: one is pulled up
    // before the next is let down, and the hydraulics are heard when one moves. It hangs there
    // for a line of the stage, stays while the stage plays, and hangs there for an alert that
    // is open. A tap sends an alert up; the next comes.
    Item {
        id: hanger
        readonly property var spoken: ApStage.caption && ApStage.caption.who !== "glados" ? ApStage.caption : null
        property int seen: 0
        readonly property var alert: sheet.ap.alerts.length > 0 ? sheet.ap.alerts[seen % sheet.ap.alerts.length] : null
        /// Who should hang there
        readonly property string want: !sheet.ap.open ? "" : spoken ? spoken.who : ApStage.playing && kept !== "" ? kept : alert ? alert.who : ""
        /// Who hangs there: its eye has the colour of that voice
        property string kept: ""
        property real down: 0
        readonly property color tint: ApStyle.eye(kept === "" ? "glados" : kept)
        // A moment later: by then the sheet has said that it comes, and a gong has been heard
        onWantChanged: { turn.interval = ApStage.patience(); turn.restart() }
        Timer { id: turn; onTriggered: hanger.change() }
        function change() {
            if (want === kept) {
                // It was on its way up and is wanted after all
                if (hoist.running) { hoist.stop(); letDown.from = down; letDown.start() }
                return
            }
            letDown.stop()
            if (down <= 0.01) arrive()
            else if (!hoist.running) {
                // Heard only when it leaves for good: where the next comes down right after it,
                // the two sounds would lie on each other
                if (sheet.ap.open && want === "") ApStage.sound("raise")
                hoist.from = down
                hoist.start()
            }
        }
        function arrive() {
            kept = want
            if (want === "") return
            if (!sheet.arriving) ApStage.sound("lower")
            letDown.from = 0
            letDown.start()
        }
        NumberAnimation { id: hoist; target: hanger; property: "down"; to: 0; duration: 600; easing.type: Easing.InCubic; onFinished: hanger.arrive() }
        NumberAnimation { id: letDown; target: hanger; property: "down"; to: 1; duration: 900; easing.type: Easing.BezierSpline; easing.bezierCurve: ApStyle.lowering }
        visible: sheet.ap.open && down > 0.01
        // Its region of the grid, from the ceiling down: the figure hangs over the first of its
        // columns, its note stands in the row under the name of the house
        readonly property var home: sheet.region("hanger")
        readonly property var column: sheet.cells(sheet.regions.hanger.x, 0, 1, 1)
        readonly property var noted: sheet.cells(sheet.regions.hanger.x + 1, sheet.regions.hanger.y + 1, sheet.regions.hanger.w - 1, 1)
        x: home.x
        y: 0
        z: 25
        width: home.width
        height: home.y + home.height
        Loader {
            id: figure
            // Large enough to read its face, in the middle of its column: the core itself is
            // about as wide as the column, and the rod it hangs on runs out of the top
            x: hanger.column.x + hanger.column.width / 2 - width / 2 - hanger.x
            width: ApStyle.px(330)
            height: ApStyle.px(384)
            /// The turrets do not hang on an arm: the claw brings one of them down
            readonly property bool carried: hanger.kept === "turrets" && sheet.clawModel !== "" && sheet.turretModel !== ""
            source: Qt.resolvedUrl(carried ? "ApClaw3D.qml" : sheet.coreModel !== "" ? "ApCore3D.qml" : "ApUnit3D.qml")
            onLoaded: {
                if (carried) { item.model = sheet.clawModel; item.turret = sheet.turretModel }
                else if (sheet.coreModel !== "") item.model = sheet.coreModel
            }
            Binding { target: figure.item; property: "tint"; value: hanger.tint; when: figure.status === Loader.Ready }
            Binding { target: figure.item; property: "down"; value: hanger.down; when: figure.status === Loader.Ready }
            Binding { target: figure.item; property: "speaking"; value: hanger.spoken !== null && ApStage.speaking; when: figure.status === Loader.Ready }
            // A core is one of the staff, carries itself like it and looks to the pointer; its
            // motors are heard
            Binding { target: figure.item; property: "who"; value: hanger.kept; when: figure.status === Loader.Ready && sheet.coreModel !== "" }
            Binding { target: figure.item; property: "lift"; value: 11; when: figure.status === Loader.Ready && sheet.coreModel !== "" && !figure.carried }
            Binding { target: figure.item; property: "watching"; value: pointer.hovered; when: figure.status === Loader.Ready && sheet.coreModel !== "" }
            Binding { target: figure.item; property: "lookX"; value: (pointer.point.position.x - hanger.x - figure.width / 2) / (sheet.width * 0.4); when: figure.status === Loader.Ready && sheet.coreModel !== "" }
            Binding { target: figure.item; property: "lookY"; value: (pointer.point.position.y - hanger.y - figure.height * 0.6) / (sheet.height * 0.5); when: figure.status === Loader.Ready && sheet.coreModel !== "" }
            Connections { target: figure.item; ignoreUnknownSignals: true; function onMoved(kind, size) { ApMotors.moved(hanger.kept, kind, size, figure.item.speaking === true) } }
        }
        // The alert it hangs there for, while nobody speaks: written beside it as a note
        ApNote {
            id: tag
            readonly property bool on: hanger.alert !== null && hanger.spoken === null && hanger.kept === hanger.alert.who
            x: hanger.noted.x - hanger.x
            y: hanger.noted.y
            width: hanger.noted.width
            height: hanger.noted.height
            verticalAlignment: Text.AlignTop
            clip: true
            leadSize: 24
            tone: ApStyle.orangeText
            lead: hanger.alert ? (sheet.ap.names[hanger.alert.who] || hanger.alert.who) : ""
            said: hanger.alert ? hanger.alert.text : ""
            opacity: on ? Math.max(0, hanger.down * 2 - 1) : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        TapHandler { enabled: hanger.spoken === null; onTapped: hanger.seen += 1 }
    }

    // The cards the stage builds: in their region under the speaker, one below the other, the
    // newest at the foot, each in whole rows. Where the rows do not hold them all, the oldest
    // fold to their head, and step back altogether if that is not enough. What stands there on
    // the grid steps back while they are up.
    Item {
        id: rail
        readonly property bool up: ApStage.cards.length > 0 && sheet.ap.open
        /// The cards that have landed, by id
        property var seen: ({})
        readonly property var home: sheet.region("stage")
        /// The height each card wants, open and folded, by id: they say it themselves
        property var wants: ({})
        readonly property real foldedH: ApStyle.px(74)
        /// Where each card stands in the region: { at, rows, folded, shown }, by its place in the list
        readonly property var plan: Grid.stack(sheet.grid, ApStage.cards.map(c => rail.wants[c.id] || ApStyle.px(200)), rail.foldedH, sheet.regions.stage.h)
        x: home.x
        y: home.y
        z: 24
        width: home.width
        height: home.height
        Repeater {
            model: ApStage.cards
            ApCard {
                id: one
                required property var modelData
                required property int index
                readonly property var spot: rail.plan[index] || { at: 0, rows: 1, folded: false, shown: false }
                readonly property var cell: sheet.cells(sheet.regions.stage.x, sheet.regions.stage.y + spot.at, sheet.regions.stage.w, spot.rows)
                width: rail.width
                y: cell.y - rail.y
                height: cell.height
                card: modelData
                folded: spot.folded
                built: ApStage.builtOf(modelData)
                tint: ApStyle.theme
                onDismissed: ApStage.removeCard(modelData.id)
                onOpenHeightChanged: rail.wants = Object.assign({}, rail.wants, { [modelData.id]: openHeight })
                Behavior on y { enabled: one.landed >= 1; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                Behavior on height { enabled: one.landed >= 1; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                // It lands from the right into its cells, once, and its corners light on their
                // crosses: a card that stood already stands
                property real landed: rail.seen[modelData.id] ? 1 : 0
                Component.onCompleted: {
                    rail.wants = Object.assign({}, rail.wants, { [modelData.id]: openHeight })
                    if (!rail.seen[modelData.id]) { rail.seen[modelData.id] = true; landed = 1 }
                }
                Behavior on landed { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                onLandedChanged: if (landed >= 1 && spot.shown) sheet.land(cell)
                // And it leaves the way it came when the stage clears its cards
                property real away: ApStage.leaving ? 1 : 0
                Behavior on away { NumberAnimation { duration: 340; easing.type: Easing.InCubic } }
                opacity: spot.shown ? Math.min(1, landed * 1.5) * (1 - away) : 0
                visible: opacity > 0.01
                transform: Translate { x: (1 - one.landed + one.away) * ApStyle.px(120) }
            }
        }
    }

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
        Behavior on y { NumberAnimation { duration: 420; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
        Behavior on opacity { NumberAnimation { duration: 220 } }
        who: kept ? (sheet.ap.names[kept.who] || kept.who) : ""
        tint: ApStyle.eye(kept ? kept.who : "glados")
        text: kept ? kept.text : ""
        typed: ApStage.typed
        speaking: ApStage.speaking
    }

    // ------------------------------------------------------------------ GLaDOS's own pointer
    // What the stage marks, starts or moves, she does with it (ApStage.hand, ApCursor)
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
            if (at.startsWith("tile:")) {
                for (let i = 0; i < tiles.count; i++) {
                    const t = tiles.itemAt(i)
                    if (t && (t.tileId === at.slice(5) || t.spec.kind === at.slice(5))) return Qt.point(scroller.x + t.x + t.width * 0.3, scroller.y + board.y + t.y + ApStyle.px(26) - scroller.contentY)
                }
            }
            return null
        }
        // It comes out of her head
        home: Qt.point(glados.x + glados.width * 0.6, glados.y + glados.height * 0.62)
        to: spot || home
        wanted: sheet.ap.open && spot !== null
        Connections { target: ApStage; function onPressedChanged() { hand.press() } }
    }

    // ------------------------------------------------------------------ GLaDOS's figure
    // She hangs before the slide: before the notes, the building, the cards and who hangs in
    // the other corner, and behind only what is said, her own pointer and an open detail. Her
    // place on the grid is still hers alone (`glados` below), but the picture of her has room
    // far beyond it, so where she turns and leans she covers what stands there, and no edge
    // cuts her off.
    Item {
        id: before
        x: glados.x
        y: glados.y
        width: glados.width
        height: glados.height
        z: 27
        ApGhost { anchors.fill: parent; round: true; waiting: sheet.gladosModel !== "" && three.status !== Loader.Ready }
        Loader {
            id: three
            anchors.fill: parent
            // Made over several frames, so the sheet keeps moving meanwhile
            asynchronous: true
            active: sheet.gladosModel !== "" && ApStage.wave >= 1
            visible: glados.figure
            opacity: status === Loader.Ready ? 1 : 0
            scale: status === Loader.Ready ? 1 : 0.94
            Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
            // Qt Quick 3D may be missing: then this fails and the lens stays
            source: active ? Qt.resolvedUrl("ApGlados.qml") : ""
            onLoaded: item.model = sheet.gladosModel
        }
        Binding { target: three.item; property: "lookX"; value: glados.look.x; when: three.status === Loader.Ready }
        Binding { target: three.item; property: "lookY"; value: glados.look.y; when: three.status === Loader.Ready }
        Binding { target: three.item; property: "down"; value: sheet.ap.open; when: three.status === Loader.Ready }
        Binding { target: three.item; property: "mode"; value: sheet.ap.thinking ? "thinking" : callout.shows || glados.speaks ? "speaking" : glados.listens ? "listening" : "idle"; when: three.status === Loader.Ready }
        // Her motors are heard
        Connections { target: three.item; ignoreUnknownSignals: true; function onMoved(kind, size) { ApMotors.moved("glados", kind, size, three.item.mode === "speaking") } }
        Binding { target: three.item; property: "roomRight"; value: sheet.cells(0, 0, 6, 1).width - glados.width; when: three.status === Loader.Ready }
        Binding { target: three.item; property: "roomBottom"; value: sheet.height - glados.height; when: three.status === Loader.Ready }
    }

    // ------------------------------------------------------------------ GLaDOS and the title
    Item {
        id: head
        anchors.fill: parent
        // Over the notes: she may hang before one, and what she answers stands on them
        z: 22

        // GLaDOS. With her figure (ApGlados: the model import.sh of ApertureAssets made) she hangs from
        // above in three dimensions, comes down when the sheet opens, follows the pointer with
        // body and head and looks to the field while you write. Without the figure it is the
        // lens of the design system, which leans a little to the pointer.
        Item {
            id: glados
            readonly property bool figure: three.status === Loader.Ready && three.item.ready
            readonly property real size: ApStyle.px(132)
            /// A line of the stage is hers and is being said
            readonly property bool speaks: ApStage.speaking && ApStage.caption !== null && ApStage.caption.who === "glados"
            // Her region of the grid: with her figure she hangs from the ceiling down into it,
            // the lens stands at its upper left corner
            readonly property var region: sheet.region("glados")
            readonly property real room: glados.figure ? region.width : size
            readonly property point home: Qt.point(region.x, glados.figure ? 0 : region.y)
            /// One of the staff has the word: she looks up to where it hangs, and listens
            readonly property bool listens: hanger.spoken !== null && ApStage.speaking && hanger.down > 0.5
            /// Where the pointer is, seen from her: -1 to 1 across, 0 at her height to 1 at the foot
            readonly property point look: {
                if (glados.listens) return Qt.point(1, 0.04)
                // What she does by hand she watches: her eye follows her own pointer
                if (hand.wanted || hand.moving) return glados.toward(hand.tipX, hand.tipY)
                if (!pointer.hovered) return field.activeFocus ? Qt.point(0.45, 0.25) : Qt.point(0, 0.3)
                return glados.toward(pointer.point.position.x, pointer.point.position.y)
            }
            /// A point of the sheet, seen from her
            function toward(px, py) {
                const c = Qt.point(home.x + room / 2, home.y + height * 0.6)
                return Qt.point(Math.max(-1, Math.min(1, (px - c.x) / (sheet.width * 0.3))), Math.max(0, Math.min(1, (py - c.y) / (sheet.height * 0.55))))
            }
            function nod() { if (glados.figure) three.item.nod(); else nodding.restart() }
            x: home.x
            y: home.y
            width: room
            height: glados.figure ? region.y + region.height : size


            Item {
                id: lens
                // While her figure is still coming its ghost stands there instead
                visible: !glados.figure && (sheet.gladosModel === "" || three.status === Loader.Error)
                readonly property real leanX: (glados.look.x) * ApStyle.px(7)
                readonly property real leanY: (glados.look.y - 0.3) * ApStyle.px(7)
                property real atX: leanX
                property real atY: leanY
                property real nod: 0
                // Not a spring: one stands still for as long as its goal moves in every frame
                Behavior on atX { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on atY { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                x: atX
                y: atY + nod
                width: glados.size
                height: glados.size
                rotation: atX * 0.9
                SequentialAnimation {
                    id: nodding
                    NumberAnimation { target: lens; property: "nod"; to: ApStyle.px(7); duration: 110; easing.type: Easing.OutQuad }
                    NumberAnimation { target: lens; property: "nod"; to: 0; duration: 280; easing.type: Easing.OutBack }
                }
                Core {
                    persona: "glados"
                    size: glados.size
                    mode: sheet.ap.thinking ? "loading" : callout.shows || glados.speaks ? "speaking" : "idle"
                    face: callout.asks ? "sceptical" : ""
                    closed: !sheet.ap.open
                }
            }
            TapHandler { onTapped: { glados.nod(); sheet.ask() } }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
        // She nods when she has something to say
        Connections {
            target: sheet.ap
            function onReplyChanged() { if (sheet.ap.reply !== "") glados.nod() }
        }


        // The title of the slide, where the slides have theirs: what GLaDOS says first, bold
        // and slanted, the state of the house as its small print, the line to ask her, and
        // the name of this machine in light capitals
        // Its region of the grid: the title hangs from the upper line, the name stands on the lower
        Item {
            id: voice
            readonly property var home: sheet.region("title")
            x: home.x
            y: home.y
            width: home.width
            height: home.height
            ApText {
                id: hello
                kind: "display"
                width: parent.width
                // As large as the slides write it, smaller only where its column is narrower
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: ApStyle.px(30)
                text: sheet.ap.greeting
            }
            ApText {
                id: summary
                y: hello.height - ApStyle.px(4)
                width: parent.width
                kind: "legal"
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                text: sheet.ap.summary
            }
            Item {
                id: askLine
                y: summary.y + summary.height + ApStyle.px(4)
                width: parent.width
                height: ApStyle.px(44)
                TextInput {
                    id: field
                    anchors { left: parent.left; right: send.left; rightMargin: ApStyle.px(10); verticalCenter: parent.verticalCenter }
                    color: ApStyle.ink
                    selectionColor: Qt.rgba(0, 0, 0, 0.18)
                    selectedTextColor: ApStyle.ink
                    font { family: ApStyle.sans; pixelSize: ApStyle.px(22) }
                    clip: true
                    enabled: !sheet.ap.thinking
                    onAccepted: { if (text.trim() !== "") { sheet.ap.say(text.trim()); text = "" } }
                    Keys.onEscapePressed: event => { if (text !== "") text = ""; else event.accepted = false }
                }
                ApText {
                    visible: field.text === ""
                    anchors { left: field.left; verticalCenter: parent.verticalCenter }
                    kind: "legal"
                    size: 22
                    color: ApStyle.inkFaint
                    text: sheet.ap.thinking ? "GLaDOS thinks …" : "Ask GLaDOS"
                }
                Symbol { id: send; anchors { right: parent.right; verticalCenter: parent.verticalCenter } name: "corner-down-left"; size: ApStyle.px(22); stroke: 1.8; color: field.activeFocus ? ApStyle.ink : ApStyle.inkSoft }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: field.activeFocus ? ApStyle.px(4) : ApStyle.leader; color: ApStyle.ink }
                // While she thinks, a third of the line runs along it
                Rectangle {
                    property real at: 0
                    visible: sheet.ap.thinking
                    anchors.bottom: parent.bottom
                    x: (parent.width - width) * at
                    width: parent.width / 3
                    height: ApStyle.px(4)
                    color: ApStyle.orange
                    SequentialAnimation on at {
                        running: sheet.ap.thinking && sheet.visible
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: 1; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1; to: 0; duration: 900; easing.type: Easing.InOutSine }
                    }
                }
                TapHandler { onTapped: field.forceActiveFocus() }
                HoverHandler { cursorShape: Qt.IBeamCursor }
            }
            ApText {
                id: name
                anchors.right: parent.right
                y: Math.max(askLine.y + askLine.height + ApStyle.px(2), parent.height - height)
                kind: "caps"
                elide: Text.ElideNone
                text: sheet.machine !== "" ? sheet.machine : "APERTURE"
            }
        }

        // What she answers, and what waits for a yes: smoked glass under her, in her region of
        // the grid and in as many rows as it needs; the notes it stands on step back
        Item {
            id: callout
            readonly property bool asks: sheet.ap.pending.length > 0
            readonly property bool shows: asks || sheet.ap.reply !== ""
            readonly property int rows: Math.min(sheet.regions.answer.h, Grid.rowsFor(sheet.grid, box.implicitHeight))
            readonly property var home: sheet.cells(sheet.regions.answer.x, sheet.regions.answer.y, sheet.regions.answer.w, rows)
            x: home.x
            y: home.y
            width: home.width
            height: home.height
            visible: opacity > 0
            opacity: shows ? 1 : 0
            z: 20
            Behavior on opacity { NumberAnimation { duration: 160 } }
            Rectangle {
                id: box
                width: parent.width
                height: parent.height
                implicitHeight: said.height + ApStyle.px(callout.asks ? 56 : 44) + actions.height
                // What waits for a yes is a form, what she says is glass; both stand square on
                // their cells
                gradient: Gradient {
                    GradientStop { position: 0; color: callout.asks ? ApStyle.form : ApStyle.alpha(ApStyle.smokeTop, 0.96) }
                    GradientStop { position: 1; color: callout.asks ? ApStyle.form : ApStyle.alpha(ApStyle.smoke, 0.96) }
                }
                border.width: callout.asks ? ApStyle.line : 0
                border.color: ApStyle.formLine
                clip: true
                // Smoke: what she says has her amber down its left edge, as every spoken line
                Rectangle { visible: !callout.asks; width: ApStyle.px(4); height: parent.height; color: ApStyle.eye("glados") }
                // The lines of the form
                Repeater {
                    model: callout.asks ? Math.floor((box.height - ApStyle.px(52)) / ApStyle.px(26)) : 0
                    Rectangle {
                        required property int index
                        x: ApStyle.px(24)
                        y: ApStyle.px(70) + index * ApStyle.px(26)
                        width: box.width - 2 * x
                        height: 1
                        color: ApStyle.formLine
                    }
                }
                Column {
                    id: said
                    x: ApStyle.px(24)
                    y: ApStyle.px(16)
                    width: parent.width - 2 * x
                    spacing: ApStyle.px(4)
                    ApText {
                        width: parent.width
                        kind: "title"
                        size: callout.asks ? 16 : 21
                        font.italic: !callout.asks
                        font.letterSpacing: callout.asks ? ApStyle.px(1) : 0
                        color: callout.asks ? ApStyle.inkSoft : ApStyle.glass
                        text: callout.asks ? "FORM 12-B · REQUEST FOR APPROVAL" : "GLaDOS"
                    }
                    ApText {
                        visible: callout.asks
                        width: parent.width
                        kind: "small"
                        color: ApStyle.inkFaint
                        text: "Filed by GLaDOS"
                    }
                    Item { visible: callout.asks; width: 1; height: ApStyle.px(4) }
                    ApText {
                        width: parent.width
                        color: callout.asks ? ApStyle.ink : ApStyle.glass
                        lineHeight: 1.37
                        wrapMode: Text.WordWrap
                        maximumLineCount: Math.max(3, Math.floor((sheet.cells(0, 0, 1, sheet.regions.answer.h).height - ApStyle.px(110)) / (ApStyle.px(19) * 1.37)))
                        text: callout.asks ? sheet.ap.pending.map(p => p.summary).join("; ") : sheet.ap.reply
                    }
                }
                Row {
                    id: actions
                    anchors { right: parent.right; bottom: parent.bottom; margins: ApStyle.px(14) }
                    spacing: ApStyle.px(8)
                    ApButton { visible: callout.asks; key: true; text: "Deny"; onClicked: sheet.ap.decide(false) }
                    ApButton { visible: callout.asks; key: true; accent: true; symbol: "check"; text: "Approve"; onClicked: sheet.ap.decide(true) }
                    ApButton { visible: !callout.asks; onGlass: true; text: "Thanks"; onClicked: sheet.ap.reply = "" }
                }
            }
        }
    }

    // ------------------------------------------------------------------ The figures
    // The notes stand on the grid of the slide: the board lies on it cell for cell. Only where
    // GLaDOS put more plates than the slide holds does it scroll, a whole row at a time.
    Flickable {
        id: scroller
        x: sheet.grid.left
        y: sheet.grid.top
        width: sheet.grid.width
        height: sheet.grid.height
        contentHeight: board.height
        clip: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        interactive: sheet.ap.held === "" && contentHeight > height + 1
        onMovementEnded: contentY = Math.max(0, Math.min(contentHeight - height, Math.round(contentY / sheet.grid.pitchY) * sheet.grid.pitchY))

        Item {
            id: board
            readonly property int rows: Math.max(sheet.gridRows, Grid.rows(sheet.ap.preview || sheet.ap.shown))
            width: scroller.width
            height: Grid.lineY(sheet.grid, rows) - sheet.grid.top - sheet.grid.gap

            Repeater {
                id: tiles
                model: sheet.ap.ids
                ApTile {
                    id: tile
                    required property string modelData
                    readonly property string tileId: modelData
                    ap: sheet.ap
                    spec: sheet.ap.specOf(modelData) || { title: "", kind: "" }
                    place: sheet.ap.placeOf(modelData)
                    grid: sheet.grid
                    editing: sheet.ap.editing
                    number: sheet.ap.numberOf(modelData)
                    /// Where it stands on the slide
                    readonly property var spot: sheet.cells(place.x, place.y, place.w, place.h)
                    function meets(r) { return spot.x < r.x + r.width && r.x < spot.x + spot.width && spot.y < r.y + r.height && r.y < spot.y + spot.height }
                    // What stands under the cards of the stage steps back while they are up, and
                    // so does what stands under what GLaDOS answers: the whole note, never a part
                    readonly property bool yields: (rail.up && meets(rail.home)) || (callout.shows && meets(callout.home))
                        || ((caption.up || ApStage.playing) && meets(caption.home))
                    opacity: yields ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 260 } }
                    // The cells it was last carried to: the layout is worked out anew only when the
                    // pointer enters other cells, not at every pixel it moves
                    property string carried: ""
                    onGrabbed: {
                        sheet.ap.held = modelData
                        sheet.ap.preview = sheet.ap.shown
                        sheet.wanted = { x: place.x, y: place.y, w: place.w, h: place.h }
                        carried = ""
                    }
                    onDragged: (px, py) => {
                        const c = Grid.column(sheet.grid, sheet.grid.left + px), r = Grid.row(sheet.grid, sheet.grid.top + py)
                        const to = { x: Math.max(0, Math.min(sheet.ap.columns - place.w, c)), y: Math.max(0, r), w: place.w, h: place.h }
                        if (JSON.stringify(to) === carried) return
                        carried = JSON.stringify(to)
                        sheet.reach(to)
                        sheet.step(Grid.move(sheet.ap.shown, modelData, to.x, to.y, sheet.ap.columns, sheet.ap.slide))
                    }
                    onSized: (pw, ph) => {
                        const w = (pw + sheet.grid.gap) / sheet.grid.pitchX, h = (ph + sheet.grid.gap) / sheet.grid.pitchY
                        const to = { x: place.x, y: place.y, w: Math.max(1, Math.min(sheet.ap.columns - place.x, Math.round(w))), h: Math.max(1, Math.round(h)) }
                        if (JSON.stringify(to) === carried) return
                        carried = JSON.stringify(to)
                        sheet.reach(to)
                        sheet.step(Grid.resize(sheet.ap.shown, modelData, to.w, to.h, sheet.ap.columns, sheet.ap.slide))
                    }
                    onReleased: {
                        const moved = !!sheet.ap.preview && !Grid.same(sheet.ap.preview, sheet.ap.shown)
                        if (sheet.ap.preview) sheet.ap.layout = sheet.ap.preview
                        sheet.ap.preview = null
                        sheet.ap.held = ""
                        sheet.wanted = null
                        sheet.ap.save()
                        // It settles on its cells: heard, and its corners light on their crosses
                        ApStage.sound(moved ? "place" : "click")
                        sheet.land(tile.spot)
                    }
                    onExpand: sheet.ap.expanded = modelData
                    onRemove: sheet.ap.removeTile(modelData)
                }
            }
        }
    }

    // Where what is held is right now, cell by cell under the hand: a frame of its size, orange
    // where it lands when it is let go, pale where it cannot stand
    Item {
        id: over
        readonly property var cellsNow: sheet.wanted
        readonly property rect spot: cellsNow ? sheet.cells(cellsNow.x, cellsNow.y - Math.round(scroller.contentY / sheet.grid.pitchY), cellsNow.w, cellsNow.h) : Qt.rect(0, 0, 0, 0)
        readonly property bool lands: {
            if (!cellsNow || !sheet.ap.preview) return false
            const t = sheet.ap.preview.find(o => o.id === sheet.ap.held)
            return !!t && t.x === cellsNow.x && t.y === cellsNow.y && t.w === cellsNow.w && t.h === cellsNow.h
        }
        visible: cellsNow !== null
        z: 26
        x: spot.x
        y: spot.y
        width: spot.width
        height: spot.height
        Behavior on x { enabled: over.visible; NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        Behavior on y { enabled: over.visible; NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        Behavior on width { enabled: over.visible; NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: over.visible; NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        Rectangle {
            anchors.fill: parent
            color: ApStyle.alpha(over.lands ? ApStyle.orange : ApStyle.ink, 0.05)
            border.width: Math.max(1, Math.round(2 * sheet.u))
            border.color: ApStyle.alpha(over.lands ? ApStyle.orange : ApStyle.ink, over.lands ? 0.9 : 0.45)
        }
    }

    // ------------------------------------------------------------------ The foot
    // Small, in the frame: the lamp that says GLaDOS is on the line, and the keys of the slide
    Item {
        id: foot
        // Under the grid, its first word on the first column's line
        x: sheet.grid.left
        y: sheet.grid.top + sheet.grid.height
        width: sheet.width * 0.5
        height: sheet.height - y - ApStyle.px(24)
        Row {
            id: desk
            anchors.verticalCenter: parent.verticalCenter
            spacing: ApStyle.px(8)
            Rectangle {
                id: lamp
                anchors.verticalCenter: parent.verticalCenter
                // The mark of the staff: a dark disc, a dark ring, the lamp in it
                width: ApStyle.px(12); height: width; radius: width / 2
                color: ApStyle.smokeTop
                border.width: ApStyle.px(1.5)
                border.color: "#3a3f46"
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.55; height: width; radius: width / 2
                    color: !sheet.ap.signedIn ? "#6b7078" : sheet.ap.thinking ? ApStyle.orange : ApStyle.lamp
                }
                SequentialAnimation on opacity {
                    running: sheet.ap.thinking && sheet.visible
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.3; duration: 450 }
                    NumberAnimation { to: 1; duration: 450 }
                }
            }
            ApText {
                anchors.verticalCenter: parent.verticalCenter
                kind: "legal"
                size: 16
                color: ApStyle.inkSoft
                text: !sheet.ap.signedIn ? "GLaDOS is signed out" : sheet.ap.thinking ? "GLaDOS thinks" : "GLaDOS is on the line"
            }
        }
        Row {
            id: keys
            anchors { left: desk.right; leftMargin: ApStyle.px(14); verticalCenter: parent.verticalCenter }
            spacing: ApStyle.px(2)
            // GLaDOS put a plate: say so, with the way back
            ApText {
                visible: !!sheet.ap.placed
                anchors.verticalCenter: parent.verticalCenter
                kind: "legal"
                size: 16
                color: ApStyle.inkSoft
                text: sheet.ap.placed ? "GLaDOS put “" + sheet.ap.placed.title + "” here" : ""
            }
            ApButton {
                visible: !!sheet.ap.placed
                bare: true
                text: "Undo"
                onClicked: { if (sheet.ap.placed) sheet.ap.removeTile("board-" + sheet.ap.placed.id); sheet.ap.placed = null }
            }
            // Arranging: what was taken away comes back here
            Repeater {
                model: sheet.ap.editing ? sheet.ap.fixedKinds.filter(k => sheet.ap.saved.hidden.indexOf(k) >= 0) : []
                ApButton {
                    required property string modelData
                    bare: true
                    symbol: "plus"
                    text: sheet.ap.kinds[modelData].title
                    onClicked: sheet.ap.addTile(modelData)
                }
            }
            ApButton { visible: sheet.ap.editing; bare: true; text: "As at first"; onClicked: { sheet.ap.reset(); ApStage.sound("place") } }
            // Whatever was moved, by hand or by GLaDOS: one press puts it back on its cells
            ApButton { visible: sheet.ap.untidy; bare: true; text: "Tidy up"; onClicked: { sheet.ap.tidy(); ApStage.sound("place") } }
            ApButton {
                bare: !sheet.ap.editing
                accent: sheet.ap.editing
                symbol: sheet.ap.editing ? "check" : "pencil"
                text: sheet.ap.editing ? "Done" : "Arrange"
                onClicked: sheet.ap.editing = !sheet.ap.editing
            }
            ApButton { bare: true; symbol: "x"; text: "Close"; onClicked: sheet.closeRequested() }
        }
    }

    // ------------------------------------------------------------------ The detail of a figure
    Item {
        id: detailLayer
        anchors.fill: parent
        z: 30
        visible: value > 0
        property real value: sheet.ap.expanded !== "" ? 1 : 0
        // It grows out of its note and shrinks back into it
        Behavior on value {
            NumberAnimation {
                duration: sheet.ap.expanded !== "" ? 360 : 260
                easing.type: sheet.ap.expanded !== "" ? Easing.OutCubic : Easing.InCubic
            }
        }

        /// Where the figure stood when it opened, in this layer
        property rect from: Qt.rect(0, 0, 0, 0)
        property string showing: ""
        /// How high what it shows is
        readonly property real wanted: shown.item ? shown.item.wanted : ApStyle.px(400)
        Connections {
            target: sheet.ap
            function onExpandedChanged() {
                if (sheet.ap.expanded === "") return
                detailLayer.showing = sheet.ap.expanded
                for (let i = 0; i < tiles.count; i++) {
                    const t = tiles.itemAt(i)
                    if (t && t.tileId === sheet.ap.expanded) {
                        const p = t.mapToItem(detailLayer, 0, 0)
                        detailLayer.from = Qt.rect(p.x, p.y, t.width, t.height)
                    }
                }
            }
        }
        // On the grid too: the middle eight columns, as many rows as it needs, in the middle
        readonly property rect to: {
            const rows = Math.min(sheet.gridRows, Grid.rowsFor(sheet.grid, Math.max(ApStyle.px(300), detailLayer.wanted + ApStyle.px(96))))
            const r = sheet.cells(2, Math.floor((sheet.gridRows - rows) / 2), sheet.ap.columns - 4, rows)
            return Qt.rect(r.x, r.y, r.width, r.height)
        }
        function mix(a, b) { return a + (b - a) * detailLayer.value }

        Rectangle {
            anchors.fill: parent
            // The slide behind it pales, as the ground of the slide
            color: ApStyle.alpha(ApStyle.slideFoot, 0.80 * detailLayer.value)
            MouseArea { anchors.fill: parent; enabled: sheet.ap.expanded !== ""; onClicked: sheet.ap.expanded = "" }
        }
        // Paper, as every note: pale, square, a fine line around it
        Rectangle {
            id: card
            x: detailLayer.mix(detailLayer.from.x, detailLayer.to.x)
            y: detailLayer.mix(detailLayer.from.y, detailLayer.to.y)
            width: detailLayer.mix(detailLayer.from.width, detailLayer.to.width)
            height: detailLayer.mix(detailLayer.from.height, detailLayer.to.height)
            color: ApStyle.plate
            border.width: ApStyle.line
            border.color: ApStyle.edge
            MouseArea { anchors.fill: parent; onClicked: {} }

            readonly property var spec: sheet.ap.specOf(detailLayer.showing)
            readonly property real inset: ApStyle.px(52)
            ApButton {
                id: shut
                z: 2
                anchors { right: parent.right; rightMargin: ApStyle.px(30); top: parent.top; topMargin: ApStyle.px(34) }
                bare: true
                symbol: "x"
                text: "Close"
                onClicked: sheet.ap.expanded = ""
            }
            Loader {
                id: shown
                x: card.inset
                y: ApStyle.px(46)
                width: parent.width - 2 * card.inset
                height: parent.height - y - ApStyle.px(40)
                // The content comes in over the last 40 % of its growth, so nothing reflows on
                // the way
                opacity: Math.max(0, (detailLayer.value - 0.6) / 0.4)
                active: !!card.spec && detailLayer.visible
                sourceComponent: ApContent {
                    ap: sheet.ap
                    tile: Object.assign({}, card.spec, { w: 12, h: 8 })
                    detail: true
                    headRoom: shut.width + ApStyle.px(10)
                }
            }
        }
    }
}
