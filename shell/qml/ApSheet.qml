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
import QtQuick.Shapes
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
    function ask() {
        // Her answer stands where the line to ask her is: asking again puts it away
        if (sheet.ap.reply !== "" && sheet.ap.pending.length === 0) sheet.ap.reply = ""
        field.forceActiveFocus()
    }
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
    /// down into theirs; her own note stands in the row under her (`voice`), and what she
    /// answers opens there and takes the rows it needs (`answer`); the cards of the stage stand
    /// in theirs while they are there, and the notes under them step back. The title block
    /// stands in the last row on the right, as wide as the long name of the programme. The
    /// building has no place of its own: it takes what the notes leave (`house` below).
    readonly property var regions: ({
        glados: { x: 0, y: 0, w: 2, h: 4 },
        voice: { x: 0, y: 3, w: 3, h: 1 },
        hanger: { x: 9, y: 0, w: 3, h: 2 },
        stage: { x: 9, y: 2, w: 3, h: 4 },
        answer: { x: 0, y: 3, w: 3, h: 5 },
        title: { x: 7, y: 7, w: 5, h: 1 }
    })
    function region(name) { const r = sheet.regions[name]; return sheet.cells(r.x, r.y, r.w, r.h) }
    /// The cells the notes may not take: where GLaDOS and the core hang, her note, and the title
    readonly property var blocked: [sheet.regions.glados, sheet.regions.voice, sheet.regions.hanger, sheet.regions.title]

    // ------------------------------------------------------------------ The building's place
    // The building takes what the notes leave and draws itself to fit (ApGrid.house): of every
    // way to draw it on the free cells, the largest, and of those about as large the one nearest
    // the middle. Notes may stand in the empty corners of its picture, never on it. Besides the
    // notes it keeps off where GLaDOS and the core hang, the title, and the column where the
    // stage builds its cards; and where her note is narrower than it wants to be (the columns
    // of a screen of 5:4), the row of her note as well. It asks one thing of the notes: no move
    // and no size that leaves it smaller than three fifths of what it is on the empty slide.
    readonly property var houseKeep: [sheet.regions.glados, sheet.regions.hanger, sheet.regions.title, sheet.regions.stage]
        .concat(sheet.region("voice").width < ApStyle.px(400) ? [sheet.regions.voice] : [])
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
        if (callout.shows) add(callout.card)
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
        add("voice", Qt.rect(voice.x, voice.y, voice.width, hello.height + askLine.height + ApStyle.px(8)))
        add("title", Qt.rect(titled.x, titled.y, titled.width, titled.height))
        const ask = askLine.mapToItem(sheet, 0, 0)
        add("ask", Qt.rect(ask.x, ask.y, askLine.width, askLine.height), false)
        add("glados", glados.region)
        add("hanger", hanger.home)
        if (tag.on) add("note", Qt.rect(hanger.x + tag.x, hanger.y + tag.y, tag.width, tag.height))
        add("building", Qt.rect(scene.x, scene.y, scene.width, scene.height))
        add("mark", Qt.rect(house.x, house.y, house.width, house.height), false)
        add("foot", Qt.rect(foot.x, foot.y, footKeys.width, foot.height), false)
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
    // The ground: the cool lavender-grey of the slides, with a light behind the drawing that
    // falls off well before the corners, and a fine grain over it so the fall does not band
    component Ground: Shape {
        preferredRendererType: Shape.GeometryRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: sheet.width * 0.5
                centerY: sheet.height * 0.435
                centerRadius: sheet.width * 0.575
                focalX: centerX
                focalY: centerY
                GradientStop { position: 0; color: ApStyle.groundLight }
                GradientStop { position: 0.55; color: ApStyle.groundMid }
                GradientStop { position: 1; color: ApStyle.groundEdge }
            }
            PathRectangle { width: sheet.width; height: sheet.height }
        }
    }
    Ground { anchors.fill: parent }

    // The title block of a slide, right-aligned in its width: the name of the programme in the
    // bold slanted face, the largest words on the slide after the mark; two legal lines in the
    // small slanted print, no wider than the name; and on one line the copyright and the name
    // of the place in light slanted capitals
    component TitleBlock: Column {
        id: block
        property string title
        property string legal
        property string name
        spacing: ApStyle.px(3)
        ApText {
            id: blockTitle
            width: parent.width
            horizontalAlignment: Text.AlignRight
            kind: "display"
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: ApStyle.px(28)
            elide: Text.ElideNone
            text: block.title
        }
        ApText {
            anchors.right: parent.right
            width: Math.min(parent.width, Math.max(blockTitle.contentWidth, ApStyle.px(420)))
            horizontalAlignment: Text.AlignRight
            kind: "legal"
            size: 15
            color: ApStyle.inkSoft
            lineHeight: ApStyle.univers ? 0.95 : 1.05
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            text: ApStyle.unwidowed(block.legal)
        }
        Item {
            width: parent.width
            height: blockName.height
            ApText {
                id: blockName
                anchors.right: parent.right
                kind: "caps"
                elide: Text.ElideNone
                text: block.name
            }
            ApText {
                anchors { right: blockName.left; rightMargin: ApStyle.px(26); baseline: blockName.baseline }
                kind: "legal"
                size: 15
                color: ApStyle.inkSoft
                elide: Text.ElideNone
                text: "© " + new Date().getFullYear() + " All Rights Reserved"
            }
        }
    }

    // The one container of the slides: the rounded card of their "FACT:" notes, a pale glass
    // with a light inner edge and a soft shadow, what it holds set in from its edge
    component FactCard: Item {
        id: fact
        default property alias content: inside.data
        readonly property real pad: ApStyle.px(22)
        implicitHeight: inside.childrenRect.height + 2 * pad
        Rectangle {
            anchors.fill: parent
            radius: ApStyle.cardRound
            color: ApStyle.card
            border.width: Math.max(1, Math.round(2 * ApStyle.u))
            border.color: ApStyle.cardEdge
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0.12, 0.125, 0.157, 0.18)
                shadowVerticalOffset: ApStyle.px(4)
                shadowHorizontalOffset: 0
                shadowBlur: 0.55
                autoPaddingEnabled: true
            }
        }
        Item {
            id: inside
            x: fact.pad
            y: fact.pad
            width: fact.width - 2 * fact.pad
            height: fact.height - 2 * fact.pad
        }
    }
    // The grain: a tile of noise, laid side by side over the ground at a few in a hundred;
    // drawn once, and again only when the slide changes its size
    Canvas {
        anchors.fill: parent
        opacity: 0.035
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            const n = 192
            const img = ctx.createImageData(n, n)
            const d = img.data
            let seed = 7
            for (let i = 0; i < d.length; i += 4) {
                seed = (seed * 16807) % 2147483647
                const v = seed % 256
                d[i] = v; d[i + 1] = v; d[i + 2] = v; d[i + 3] = 255
            }
            for (let y = 0; y < height; y += n)
                for (let x = 0; x < width; x += n) ctx.putImageData(img, x, y)
        }
    }
    // A press on the slide takes the keyboard from a field; nothing goes through it
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: sheet.forceActiveFocus(); onWheel: wheel => wheel.accepted = true }
    HoverHandler { id: pointer }

    // The grid of the slide is not drawn while the slide is read: nothing lies on the ground but
    // what has a job. While the notes are arranged it shows as the seams of the white wall
    // panels of a test chamber: a fine white line around every cell. What has landed lights the corners of its cells in blue for a moment; what is held
    // shows its own.
    Item {
        id: marks
        anchors.fill: parent
        readonly property int columns: sheet.grid.columns
        readonly property int rows: sheet.grid.rows
        readonly property real arm: Math.max(4, Math.round(9 * sheet.u))
        readonly property real pen: Math.max(1, Math.round(sheet.u))
        /// 0 while the slide is read, 1 while it is arranged
        property real open: sheet.ap.editing ? 1 : 0
        Behavior on open {
            NumberAnimation {
                duration: sheet.ap.editing ? 320 : 240
                easing.type: sheet.ap.editing ? Easing.OutCubic : Easing.InCubic
            }
        }
        /// The cross of the line c and the line r, in pixels of the slide
        function at(c, r) {
            return Qt.point(c >= columns ? sheet.grid.left + sheet.grid.width : Grid.lineX(sheet.grid, c) - sheet.grid.gap / 2,
                r >= rows ? sheet.grid.top + sheet.grid.height : Grid.lineY(sheet.grid, r) - sheet.grid.gap / 2)
        }
        /// The four corners of the cells of a rectangle of the slide
        function bounds(r) {
            return [Qt.point(r.x, r.y), Qt.point(r.x + r.width, r.y), Qt.point(r.x, r.y + r.height), Qt.point(r.x + r.width, r.y + r.height)]
        }
        // The panels: each cell, pale, with the seam around it; they come up from the middle of
        // their cell as the grid opens, row by row
        Repeater {
            model: marks.columns * marks.rows
            Rectangle {
                required property int index
                readonly property var cell: sheet.cells(index % marks.columns, Math.floor(index / marks.columns), 1, 1)
                readonly property real lag: Math.floor(index / marks.columns) * 0.06
                readonly property real p: Math.max(0, Math.min(1, (marks.open - lag) / (1 - 0.42)))
                visible: p > 0
                x: cell.x - sheet.grid.gap / 2 + (1 - p) * sheet.grid.pitchX * 0.04
                y: cell.y - sheet.grid.gap / 2 + (1 - p) * sheet.grid.pitchY * 0.04
                width: sheet.grid.pitchX - (1 - p) * sheet.grid.pitchX * 0.08
                height: sheet.grid.pitchY - (1 - p) * sheet.grid.pitchY * 0.08
                color: "transparent"
                border.width: marks.pen
                border.color: Qt.rgba(1, 1, 1, 0.35 * p)
            }
        }
        // A corner of a cell, as two short strokes
        component Corner: Item {
            property real across: marks.arm
            property real down: marks.arm
            property real sx: 1
            property real sy: 1
            property color color: ApStyle.blue
            readonly property real w: Math.max(1, Math.round(2 * sheet.u))
            Rectangle { x: parent.sx > 0 ? 0 : -parent.across; y: parent.sy > 0 ? 0 : -parent.w; width: parent.across; height: parent.w; color: parent.color }
            Rectangle { x: parent.sx > 0 ? 0 : -parent.w; y: parent.sy > 0 ? 0 : -parent.down; width: parent.w; height: parent.down; color: parent.color }
        }
        // The cells of what is held: where it lands when it is let go
        Repeater {
            model: sheet.ap.held !== "" && sheet.ap.preview ? marks.bounds((() => {
                const t = sheet.ap.preview.find(o => o.id === sheet.ap.held)
                return t ? sheet.cells(t.x, t.y - Math.round(scroller.contentY / sheet.grid.pitchY), t.w, t.h) : Qt.rect(0, 0, 0, 0)
            })()) : []
            Corner {
                required property var modelData
                required property int index
                x: modelData.x
                y: modelData.y
                sx: index % 2 === 0 ? 1 : -1
                sy: index < 2 ? 1 : -1
                across: marks.arm * 1.6
                down: marks.arm * 1.6
                Behavior on x { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            }
        }
        // What has landed: its corners light and go out
        Component {
            id: flare
            Corner {
                id: one
                property int delay: 0
                property real t: 1
                across: marks.arm * (2.2 - 1.2 * t)
                down: marks.arm * (2.2 - 1.2 * t)
                color: ApStyle.alpha(ApStyle.blue, 1 - t)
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
            function onLanded(r, delay) {
                marks.bounds(r).forEach((p, i) => flare.createObject(marks, { x: p.x, y: p.y, sx: i % 2 === 0 ? 1 : -1, sy: i < 2 ? 1 : -1, delay: delay }))
            }
        }
    }

    // The frame of the investment slides: a dark slate bezel around the slide, thick at most of
    // it and thin where the slide reaches into it, every step and every inner corner cut at
    // forty-five degrees, and two notches down the right edge where the slide runs to the edge.
    // It frames and does nothing else; who hangs from the ceiling hangs before it.
    Shape {
        id: frame
        anchors.fill: parent
        z: 21
        preferredRendererType: Shape.CurveRenderer
        readonly property real thick: ApStyle.px(24)
        readonly property real thin: ApStyle.px(7)
        readonly property real mid: ApStyle.px(15)
        readonly property real cut: ApStyle.px(13)
        /// The band at the foot on the left, where the keys of the slide are stamped
        readonly property real band: ApStyle.px(28)
        /// The five teeth in the top edge at the right, as on the slides: square notches
        readonly property real tooth: ApStyle.px(10)
        readonly property var teeth: {
            const out = [], w = 13 / 1920, gap = 18 / 1920
            for (let i = 0; i < 5; i++) {
                const at = 0.893 + i * (w + gap)
                out.push([at, thick - tooth, true], [at + w, thick, true])
            }
            return out
        }
        /// The depth of the bezel along each edge, as [where it begins, its depth], from the
        /// upper left clockwise; where the depth changes, the step is cut at forty-five degrees,
        /// or square where a third value says so
        readonly property var alongTop: [[0, thick], [0.158, thin], [0.452, thick], [0.566, thin], [0.742, thick]].concat(teeth)
        readonly property var alongRight: [[0, thick], [0.33, 0], [0.365, mid], [0.645, 0], [0.68, thick]]
        readonly property var alongFoot: [[0, thick], [0.255, thin], [0.56, band]]
        readonly property var alongLeft: [[0, thin], [0.15, thick], [0.86, thin]]
        /// The inner outline of the bezel, clockwise
        readonly property var inner: {
            const W = width, H = height, c = cut
            const out = []
            const depth = (edge, f) => { let d = edge[0][1]; for (const s of edge) if (f >= s[0]) d = s[1]; return d }
            // An edge from its start to its end, the coordinate along it running from a to b;
            // put(along, depth) turns that into a point of the slide
            const walk = (edge, len, put) => {
                for (let i = 1; i < edge.length; i++) {
                    const at = edge[i][0] * len, d0 = edge[i - 1][1], d1 = edge[i][1], step = edge[i][2] ? 0 : Math.abs(d1 - d0) / 2
                    out.push(put(at - step, d0), put(at + step, d1))
                }
            }
            const top = alongTop, right = alongRight, foot = alongFoot, left = alongLeft
            const T0 = depth(top, 0), T1 = depth(top, 1), R0 = depth(right, 0), R1 = depth(right, 1)
            const F0 = depth(foot, 0), F1 = depth(foot, 1), L0 = depth(left, 0), L1 = depth(left, 1)
            // Along the top, left to right
            out.push(Qt.point(L1 + c, T0))
            walk(top, W, (a, d) => Qt.point(a, d))
            out.push(Qt.point(W - R0 - c, T1), Qt.point(W - R0, T1 + c))
            // Down the right
            walk(right, H, (a, d) => Qt.point(W - d, a))
            out.push(Qt.point(W - R1, H - F0 - c), Qt.point(W - R1 - c, H - F0))
            // Along the foot, right to left: its stops are given from the right
            walk(foot, W, (a, d) => Qt.point(W - a, H - d))
            out.push(Qt.point(L0 + c, H - F1), Qt.point(L0, H - F1 - c))
            // Up the left: its stops are given from the foot
            walk(left, H, (a, d) => Qt.point(d, H - a))
            out.push(Qt.point(L1, T0 + c), Qt.point(L1 + c, T0))
            return out
        }
        ShapePath {
            strokeColor: "transparent"
            fillColor: ApStyle.slate
            fillRule: ShapePath.OddEvenFill
            startX: 0; startY: 0
            PathLine { x: frame.width; y: 0 }
            PathLine { x: frame.width; y: frame.height }
            PathLine { x: 0; y: frame.height }
            PathLine { x: 0; y: 0 }
            PathPolyline { path: frame.inner }
        }
    }

    // The mark of the house, where the slides have theirs: GLaDOS hangs in the upper left, so it
    // stands in the upper right, its top a little under the bezel and its end on the last
    // column's line. A core hangs in the first column of the same cells, so the mark takes the
    // two columns beside it, about as large as the slides set theirs, and keeps clear of the
    // core's note in the row below
    ApMark {
        id: house
        anchors { right: parent.right; rightMargin: sheet.width - sheet.grid.left - sheet.grid.width; top: parent.top; topMargin: ApStyle.px(48) }
        height: Math.min(ApStyle.px(74), sheet.cells(sheet.regions.hanger.x + 1, 0, sheet.regions.hanger.w - 1, 1).width / 4)
        width: implicitWidth
        color: ApStyle.slate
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
            lead: hanger.alert ? (sheet.ap.names[hanger.alert.who] || hanger.alert.who) : ""
            said: hanger.alert ? hanger.alert.text : ""
            opacity: on ? Math.max(0, hanger.down * 2 - 1) : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        // A short leader from the note level across to the rim of the core, where there is room
        Item {
            opacity: tag.opacity
            visible: opacity > 0 && tag.x - x > ApStyle.px(20)
            readonly property real rim: hanger.column.x + hanger.column.width / 2 + ApStyle.px(64) - hanger.x
            x: rim
            y: tag.y + ApStyle.px(15)
            Rectangle { y: -height / 2; width: tag.x - parent.x - ApStyle.px(8); height: ApStyle.leader; antialiasing: true; color: ApStyle.rule }
            Rectangle { x: -width / 2; y: -height / 2; width: ApStyle.dot; height: width; radius: width / 2; color: ApStyle.rule }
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
        readonly property real foldedH: ApStyle.px(64)
        /// Where each card stands in the region: { at, rows, folded, shown }, by its place in the list
        readonly property var plan: Grid.stack(sheet.grid, ApStage.cards.map(c => rail.wants[c.id] || ApStyle.px(200)), rail.foldedH, sheet.regions.stage.h)
        /// The cards stand one under the other as tall as what they hold, fourteen apart, the
        /// first on the region's upper line; which fold and which step back the plan says
        readonly property real gap: ApStyle.px(14)
        readonly property var tops: {
            const out = []
            let y = 0
            ApStage.cards.forEach((c, i) => {
                const s = rail.plan[i]
                out.push(y)
                if (s && s.shown) y += (s.folded ? rail.foldedH : (rail.wants[c.id] || ApStyle.px(200))) + rail.gap
            })
            return out
        }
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
                readonly property var cell: Qt.rect(rail.x, rail.y + y, width, height)
                width: rail.width
                y: rail.tops[index] || 0
                height: Math.min(implicitHeight, rail.height - y)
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


        // Her own note, in the row under her, as every speaking thing on the slides has its
        // words beside it: her greeting as its first words, a line of her own after it, and under
        // them the line to ask her, a hairline with the word for it. What she answers and what
        // waits for a yes open in the same place, on the card of the slides' "FACT:" notes, and
        // the note gives way to them. A short leader goes up from it to her.
        Item {
            id: voice
            readonly property var home: sheet.region("voice")
            x: home.x
            y: home.y
            width: Math.min(home.width, ApStyle.px(400))
            height: home.height
            opacity: callout.shows ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            ApNote {
                id: hello
                width: parent.width
                lead: sheet.ap.greeting
                said: !sheet.ap.signedIn ? "I cannot see the house while you are signed out."
                    : sheet.ap.thinking ? "I am thinking. Do not rush me." : "Ask, and I will look into it."
            }
            Item {
                id: askLine
                y: hello.height + ApStyle.px(8)
                width: Math.min(parent.width, ApStyle.px(360))
                height: ApStyle.px(30)
                TextInput {
                    id: field
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: ApStyle.px(6) }
                    color: ApStyle.ink
                    selectionColor: ApStyle.alpha(ApStyle.blue, 0.3)
                    selectedTextColor: ApStyle.ink
                    font { family: ApStyle.sans; pixelSize: ApStyle.px(16) }
                    clip: true
                    enabled: !sheet.ap.thinking
                    onAccepted: { if (text.trim() !== "") { sheet.ap.say(text.trim()); text = "" } }
                    Keys.onEscapePressed: event => { if (text !== "") text = ""; else event.accepted = false }
                }
                ApText {
                    visible: field.text === ""
                    anchors { left: field.left; baseline: field.baseline }
                    kind: "legal"
                    size: 15
                    color: ApStyle.inkSoft
                    text: sheet.ap.thinking ? "GLaDOS thinks …" : "Ask GLaDOS"
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: field.activeFocus ? Math.max(1, Math.round(2 * ApStyle.u)) : ApStyle.line; color: ApStyle.rule }
                // While she thinks, a third of the line runs along it, blue: it is now
                Rectangle {
                    property real at: 0
                    visible: sheet.ap.thinking
                    anchors.bottom: parent.bottom
                    x: (parent.width - width) * at
                    width: parent.width / 3
                    height: Math.max(1, Math.round(2 * ApStyle.u))
                    color: ApStyle.blue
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
        }
        // The leader from her note, or what opens in its place, up to her
        Item {
            id: toHer
            readonly property real from: callout.shows ? callout.y : voice.y
            readonly property real to: glados.figure ? sheet.region("voice").y - ApStyle.px(58) : glados.y + glados.size + ApStyle.px(6)
            visible: sheet.ap.open && from - to > ApStyle.px(8)
            x: voice.x + Math.min(voice.width * 0.42, ApStyle.px(160))
            y: to
            Rectangle { x: -width / 2; y: 0; width: ApStyle.leader; height: toHer.from - toHer.to - ApStyle.px(6); antialiasing: true; color: ApStyle.rule }
            Rectangle { x: -width / 2; y: -height / 2; width: ApStyle.dot; height: width; radius: width / 2; color: ApStyle.rule }
        }

        // What she answers, and what waits for a yes: on the card of the slides' "FACT:" notes,
        // where her own note stands, as tall as what it says and in as many rows as that takes;
        // the notes it stands on step back. Its first word names it, its text is set bold and
        // slanted as those cards set theirs, and its keys are words.
        Item {
            id: callout
            readonly property bool asks: sheet.ap.pending.length > 0
            readonly property bool shows: asks || sheet.ap.reply !== ""
            readonly property var home: sheet.region("answer")
            /// What it takes of the slide while it shows
            readonly property rect card: Qt.rect(x, y, width, height)
            x: home.x
            y: home.y
            width: Math.min(home.width, ApStyle.px(400))
            height: box.implicitHeight
            visible: opacity > 0
            opacity: shows ? 1 : 0
            z: 20
            Behavior on opacity { NumberAnimation { duration: 160 } }
            FactCard {
                id: box
                width: parent.width
                height: parent.height
                Column {
                    id: said
                    width: parent.width
                    spacing: ApStyle.px(4)
                    ApText {
                        kind: "title"
                        size: 16
                        color: ApStyle.cardInk
                        text: callout.asks ? "Request:" : "GLaDOS:"
                    }
                    ApText {
                        id: request
                        width: parent.width
                        kind: "title"
                        color: ApStyle.cardInk
                        lineHeightMode: Text.FixedHeight
                        lineHeight: ApStyle.px(20)
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                        maximumLineCount: Math.max(3, Math.floor((sheet.cells(0, 0, 1, sheet.regions.answer.h).height - ApStyle.px(110)) / ApStyle.px(20)))
                        text: ApStyle.unwidowed(callout.asks ? sheet.ap.pending.map(p => p.summary).join("; ") + "." : sheet.ap.reply)
                    }
                    Item { width: 1; height: ApStyle.px(6) }
                    Row {
                        id: actions
                        anchors.right: parent.right
                        spacing: ApStyle.px(18)
                        ApButton { visible: callout.asks; ink: ApStyle.cardInk; text: "Deny"; onClicked: sheet.ap.decide(false) }
                        ApButton { visible: callout.asks; ink: ApStyle.cardInk; text: "Approve"; onClicked: sheet.ap.decide(true) }
                        ApButton { visible: !callout.asks; ink: ApStyle.cardInk; text: "Thanks"; onClicked: sheet.ap.reply = "" }
                    }
                }
            }
        }

        // The title block, where the slides have theirs and set as they set it, right-aligned
        // on the foot of the slide: the name of the programme, the legal lines with the state
        // of the house in them, and the copyright with the name of this machine in light
        // capitals on one line
        TitleBlock {
            id: titled
            readonly property var home: sheet.region("title")
            x: home.x
            width: home.width
            y: sheet.height - frame.thick - ApStyle.px(14) - height
            title: "Domestic Computing Enrichment Initiative"
            legal: (sheet.machine !== "" ? sheet.machine : "This machine") + " is a registered workstation of Aperture Science dba Aperture Laboratories. " + sheet.ap.summary
            name: sheet.machine !== "" ? sheet.machine : "APERTURE"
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
                    /// Whether it meets what it says: its words stand 14 units inside its cells
                    function covered(r) { const i = ApStyle.px(14); return spot.x + i < r.x + r.width && r.x < spot.x + spot.width - i && spot.y + i < r.y + r.height && r.y < spot.y + spot.height - i }
                    // What stands under the cards of the stage steps back while they are up, and
                    // so does what stands under what GLaDOS answers: the whole note, never a part
                    readonly property bool yields: (rail.up && meets(rail.home)) || (callout.shows && covered(callout.card))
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

    // Where what is held is right now, cell by cell under the hand: a frame of its size, blue
    // where it lands when it is let go, faint where it cannot stand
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
            color: ApStyle.alpha(over.lands ? ApStyle.blue : ApStyle.ink, 0.06)
            border.width: Math.max(1, Math.round(2 * sheet.u))
            border.color: ApStyle.alpha(over.lands ? ApStyle.blue : ApStyle.ink, over.lands ? 0.9 : 0.4)
        }
    }

    // ------------------------------------------------------------------ The foot
    // Stamped into the band of the bezel at the foot on the left, as the slides mark their
    // frames: the lamp that says GLaDOS is on the line and the keys of the slide, in small
    // spaced capitals of a light grey, faint until the pointer comes near them. While a detail
    // is open its key closes the detail.
    Item {
        id: foot
        z: 31
        x: ApStyle.px(60)
        y: sheet.height - frame.band
        width: sheet.width * 0.5
        height: frame.band
        readonly property bool near: footNear.hovered
        HoverHandler { id: footNear }
        Row {
            id: footKeys
            anchors.verticalCenter: parent.verticalCenter
            spacing: ApStyle.px(30)
            ApButton {
                stamp: true
                lamp: !sheet.ap.signedIn ? "off" : sheet.ap.thinking ? "now" : "on"
                text: !sheet.ap.signedIn ? "GLaDOS signed out" : sheet.ap.thinking ? "GLaDOS thinks" : "GLaDOS on the line"
                enabled: true
            }
            // GLaDOS put a plate: say so, with the way back
            ApButton {
                visible: !!sheet.ap.placed && detailLayer.showing === ""
                stamp: true
                text: sheet.ap.placed ? "Undo “" + sheet.ap.placed.title + "”" : ""
                onClicked: { if (sheet.ap.placed) sheet.ap.removeTile("board-" + sheet.ap.placed.id); sheet.ap.placed = null }
            }
            // Arranging: what was taken away comes back here
            Repeater {
                model: sheet.ap.editing ? sheet.ap.fixedKinds.filter(k => sheet.ap.saved.hidden.indexOf(k) >= 0) : []
                ApButton {
                    required property string modelData
                    stamp: true
                    text: "Add " + sheet.ap.kinds[modelData].title
                    onClicked: sheet.ap.addTile(modelData)
                }
            }
            ApButton { visible: sheet.ap.editing; stamp: true; text: "As at first"; onClicked: { sheet.ap.reset(); ApStage.sound("place") } }
            // Whatever was moved, by hand or by GLaDOS: one press puts it back on its cells
            ApButton { visible: sheet.ap.untidy && !sheet.ap.editing && detailLayer.showing === ""; stamp: true; quiet: true; near: foot.near; text: "Tidy up"; onClicked: { sheet.ap.tidy(); ApStage.sound("place") } }
            ApButton {
                visible: detailLayer.showing === ""
                stamp: true
                quiet: !sheet.ap.editing
                near: foot.near
                text: sheet.ap.editing ? "Done" : "Arrange"
                onClicked: sheet.ap.editing = !sheet.ap.editing
            }
            ApButton {
                stamp: true
                quiet: true
                near: foot.near
                text: "Close"
                onClicked: { if (detailLayer.showing !== "" && sheet.ap.expanded !== "") sheet.ap.expanded = ""; else sheet.closeRequested() }
            }
        }
    }
    // ------------------------------------------------------------------ The detail of a figure
    // A slide of its own over the slide: the ground again inside the bezel, the mark top left,
    // what the note shows in full in the outlined box of a legend, and the title block of its
    // programme at the foot. Its key is stamped into the bezel (`foot`).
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
        /// How high what it shows is. It is taken after the content has settled, not bound:
        /// the content's height follows the card's, which follows this
        property real wanted: ApStyle.px(400)
        function measure() { if (shown.item) wanted = shown.item.wanted }
        Connections {
            target: shown.item
            ignoreUnknownSignals: true
            function onWantedChanged() { Qt.callLater(detailLayer.measure) }
        }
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
        // On the grid too: the middle eight columns, over the row of the title block, as high
        // as what it shows and in the middle of that height
        readonly property rect to: {
            const most = sheet.cells(2, 0, sheet.ap.columns - 4, sheet.gridRows - 1)
            const high = Math.min(most.height, Math.max(ApStyle.px(300), detailLayer.wanted + ApStyle.px(60)))
            return Qt.rect(most.x, most.y + Math.round((most.height - high) / 2), most.width, high)
        }
        function mix(a, b) { return a + (b - a) * detailLayer.value }
        /// The detail is a slide of its own, with the title block of its programme
        readonly property var programme: ({
            facility: { title: "Machine Inventory Initiative", name: "THE FLEET",
                legal: "Every machine of the house, room by room, with what it is at. Readings are taken by the monitoring and may not be used as evidence." },
            todos: { title: "Obligation Fulfilment Programme", name: "THE WAY OUT",
                legal: "Every open to-do, and the line to add one. A to-do ticked off is gone for good, as is the time it took." },
            today: { title: "Temporal Allocation Schedule", name: "THE WEEK",
                legal: "Today and the next seven days, as the calendar has them. Appointments are binding." },
            system: { title: "Workstation Wellness Survey", name: sheet.machine !== "" ? sheet.machine : "THIS MACHINE",
                legal: "This machine taken apart: what it holds, what it uses and how long it has run without complaint." },
            staff: { title: "Personnel Communications Record", name: "THE STAFF",
                legal: "Every message of the staff. A message read is taken off the record and cannot be unread." }
        })
        readonly property var told: {
            const spec = sheet.ap.specOf(detailLayer.showing)
            const kind = spec ? spec.kind : ""
            return detailLayer.programme[kind] || { title: (spec && spec.title) || "A plate", name: "GLaDOS", legal: "A plate GLaDOS put on the slide, and the rows it shows." }
        }

        // The ground of the slide again, inside the bezel: the bezel, the keys stamped into it
        // and who hangs before it stay
        Shape {
            anchors.fill: parent
            opacity: detailLayer.value
            preferredRendererType: Shape.GeometryRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: sheet.width * 0.5
                    centerY: sheet.height * 0.435
                    centerRadius: sheet.width * 0.575
                    focalX: centerX
                    focalY: centerY
                    GradientStop { position: 0; color: ApStyle.groundLight }
                    GradientStop { position: 0.55; color: ApStyle.groundMid }
                    GradientStop { position: 1; color: ApStyle.groundEdge }
                }
                startX: frame.inner.length > 0 ? frame.inner[0].x : 0
                startY: frame.inner.length > 0 ? frame.inner[0].y : 0
                PathPolyline { path: frame.inner }
            }
            MouseArea { anchors.fill: parent; enabled: sheet.ap.expanded !== ""; onClicked: sheet.ap.expanded = "" }
        }
        // The mark where the slides have it, top left
        ApMark {
            x: sheet.grid.left
            y: ApStyle.px(48)
            height: ApStyle.px(74)
            width: implicitWidth
            color: ApStyle.slate
            opacity: detailLayer.value
        }
        TitleBlock {
            readonly property var home: sheet.region("title")
            x: home.x
            width: home.width
            y: sheet.height - frame.thick - ApStyle.px(14) - height
            opacity: Math.max(0, (detailLayer.value - 0.5) / 0.5)
            title: detailLayer.told.title
            legal: detailLayer.told.legal
            name: detailLayer.told.name
        }
        // What it shows, in the outlined box of a legend: a fine line around it and nothing in it
        Rectangle {
            id: card
            x: detailLayer.mix(detailLayer.from.x, detailLayer.to.x)
            y: detailLayer.mix(detailLayer.from.y, detailLayer.to.y)
            width: detailLayer.mix(detailLayer.from.width, detailLayer.to.width)
            height: detailLayer.mix(detailLayer.from.height, detailLayer.to.height)
            color: "transparent"
            border.width: ApStyle.line
            border.color: ApStyle.rule
            MouseArea { anchors.fill: parent; onClicked: {} }

            readonly property var spec: sheet.ap.specOf(detailLayer.showing)
            readonly property real inset: ApStyle.px(28)
            Loader {
                id: shown
                x: card.inset
                y: ApStyle.px(26)
                width: parent.width - 2 * card.inset
                height: parent.height - y - ApStyle.px(26)
                // The content comes in over the last 40 % of its growth, so nothing reflows on
                // the way
                opacity: Math.max(0, (detailLayer.value - 0.6) / 0.4)
                active: !!card.spec && detailLayer.visible
                onLoaded: detailLayer.measure()
                sourceComponent: ApContent {
                    ap: sheet.ap
                    tile: Object.assign({}, card.spec, { w: 12, h: 8 })
                    detail: true
                }
            }
        }
    }
}
