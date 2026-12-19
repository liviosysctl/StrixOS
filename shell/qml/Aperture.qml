// Aperture: GLaDOS's sheet over the desktop. Super Page Up (or the mark in the bar) lets it come
// down from the top over the screen in front, like a scratchpad, and takes it back up; Escape or
// a click below it does too. It changes no theme and no workspace: everything underneath stays.
//
// On it a grid of tiles with live data (ApTile, ApContent): GLaDOS and her field, the to-dos,
// today, this machine, the staff, and the plates GLaDOS puts there herself (board_put). The grid
// has 12 columns; a tile has a size in whole cells inside its limits and shows more as it grows.
// The pencil arranges: drag a tile, size it at its corner, the others make room live and rise
// into gaps (ApGrid.js), a tile goes with its x and comes back under "Add". The arrow of a tile
// opens its detail over the grid, grown out of the tile, with everything and what can be done.
// Where the tiles stand is kept in ~/.config/strix/aperture-grid.json.
//
// The keys of Aperture (Super Alt and a key, menu.toml) work while it is down: Hyprland is in its
// submap then (Desks).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Strix
import Strix.Shell
import "ApGrid.js" as Grid

Scope {
    id: root

    readonly property bool open: Desks.apertureOpen
    property bool editing: false
    /// The tile whose detail is open
    property string expanded: ""

    // ================================================================== The data
    Backend {
        id: assistant
        service: "assistant"
        onFailed: (method, message) => {
            if (method === "status") root.signedIn = false
            else if (method === "chat" || method === "confirm") { root.thinking = false; root.reply = "That did not work: " + message }
        }
    }
    signal refreshed()
    signal askRequested()

    property bool signedIn: false
    property var todos: []
    property var today: []
    property var week: []
    property var staff: []
    property var plates: []
    property var seenPlates: null
    property var placed: null
    property date now: clock.date
    property string conversation: ""
    property var pending: []
    property string reply: ""
    property bool thinking: false
    readonly property var names: ({
        glados: "GLaDOS", wheatley: "Wheatley", anxiety: "Anxiety Core", anger: "Anger Core",
        morality: "Morality Core", curiosity: "Curiosity Core", space: "Space Core",
        adventure: "Adventure Core", turrets: "Turrets", atlas: "Atlas", pbody: "P-body"
    })

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property string greeting: {
        const h = clock.date.getHours()
        return h >= 5 && h < 12 ? "Good morning." : h >= 12 && h < 18 ? "Good afternoon." : "Good evening."
    }
    readonly property string summary: {
        if (!root.signedIn) return "Not signed in. Super A opens the sidebar for that."
        const parts = []
        parts.push(root.todos.length === 0 ? "No to-do is open" : root.todos.length + (root.todos.length === 1 ? " to-do is open" : " to-dos are open"))
        parts.push(root.today.length === 0 ? "nothing in the calendar today" : root.today.length + (root.today.length === 1 ? " appointment today" : " appointments today"))
        if (root.staff.length > 0) parts.push(root.staff.length + " from the staff")
        return parts.join(", ") + "."
    }

    function events(list) {
        return (list || []).filter(i => i.kind === "event" || i.due)
            .sort((a, b) => (a.starts_at || a.due || "").localeCompare(b.starts_at || b.due || ""))
    }
    function load() {
        assistant.call("status", {}, r => {
            root.signedIn = !!(r && r.signed_in)
            if (!root.signedIn) return
            assistant.call("items", { kind: "todo", status: "open", limit: 100 }, list => root.todos = list || [])
            const from = new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate())
            const day = 24 * 3600 * 1000
            assistant.call("calendar", { from: from.toISOString(), to: new Date(from.getTime() + day).toISOString() }, list =>
                root.today = root.events(list).filter(i => i.kind === "event"))
            assistant.call("calendar", { from: from.toISOString(), to: new Date(from.getTime() + 7 * day).toISOString() }, list =>
                root.week = root.events(list))
            assistant.call("messages", { limit: 50 }, list => root.staff = (list || []).filter(m => !m.acked_at))
            assistant.call("board", {}, list => root.boardArrived(list || []))
            root.refreshed()
        })
    }
    function boardArrived(list) {
        if (root.seenPlates !== null) {
            const fresh = list.filter(p => root.seenPlates.indexOf(p.id) < 0 && p.created_by === "glados")
            if (fresh.length > 0) { root.placed = fresh[fresh.length - 1]; placedTimer.restart() }
        }
        root.seenPlates = list.map(p => p.id)
        root.plates = list
        root.rebuild()
    }
    function tick(item) {
        root.todos = root.todos.filter(t => t.key !== item.key)
        assistant.call("item_update", { key: item.key, status: "done" }, () => {})
    }
    function addTodo(title) {
        assistant.call("item_create", { kind: "todo", title: title }, () => root.load())
    }
    function ack(message) {
        root.staff = root.staff.filter(m => m.id !== message.id)
        assistant.call("ack", { id: message.id }, () => {})
    }
    function say(text) {
        if (!root.signedIn) { root.reply = "Sign in first: Super A opens the sidebar, and it shows the code."; return }
        root.thinking = true
        const params = { text: text }
        if (root.conversation !== "") params.conversation = root.conversation
        assistant.call("chat", params, r => root.answered(r))
    }
    function answered(r) {
        root.thinking = false
        if (r.conversation) root.conversation = r.conversation
        root.pending = r.pending || []
        root.reply = (r.reply || "").replace(/\*\*|`/g, "")
        root.load()
    }
    function decide(approve) {
        root.pending = []
        root.thinking = true
        assistant.call("confirm", { conversation: root.conversation, approve: approve }, r => root.answered(r))
    }
    /// The rows of a plate of GLaDOS, by its kind
    function plateRows(plate, all, done) {
        const k = plate.kind, arg = plate.arg
        const day = s => Qt.formatDateTime(new Date(s), "ddd HH:mm")
        if (k === "list") {
            assistant.call("items", { kind: "todo", status: "open", list: arg, limit: 50 }, r =>
                done((r || []).map(t => ({ key: t.key, text: t.title, end: t.due ? Qt.formatDateTime(new Date(t.due), "d MMM") : "" }))))
        } else if (k === "days") {
            const from = new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate())
            const to = new Date(from.getTime() + (parseInt(arg) || 7) * 24 * 3600 * 1000)
            assistant.call("calendar", { from: from.toISOString(), to: to.toISOString() }, r =>
                done(root.events(r).map(i => ({ code: day(i.starts_at || i.due), text: i.title }))))
        } else if (k === "item") {
            assistant.call("item", { key: arg }, r => done(r ? [{ text: r.title, body: r.body || "" }] : []))
        } else if (k === "search") {
            assistant.call("search", { q: arg }, r => done(((r && r.items) || []).map(i => ({ code: i.key, text: i.title }))))
        } else if (k === "staff") {
            done(root.staff.map(m => ({ code: Qt.formatDateTime(new Date(m.created_at), "HH:mm"), text: m.text })))
        } else done([])
    }
    Timer { interval: 60000; running: root.open; repeat: true; triggeredOnStart: true; onTriggered: root.load() }
    Timer { id: placedTimer; interval: 12000; onTriggered: root.placed = null }

    // This machine
    property real cpu: 0
    property var cpuLast: null
    property real memUsed: 0
    property real memShare: 0
    property real disk: 0
    FileView { id: stat; path: "/proc/stat"; printErrors: false }
    FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false }
    Timer {
        interval: 2000
        running: root.open
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stat.reload()
            meminfo.reload()
            const c = (stat.text().split("\n")[0] || "").trim().split(/\s+/).slice(1).map(Number)
            if (c.length >= 5) {
                const idle = c[3] + c[4], total = c.reduce((a, b) => a + b, 0)
                if (root.cpuLast && total > root.cpuLast.total) root.cpu = Math.max(0, 1 - (idle - root.cpuLast.idle) / (total - root.cpuLast.total))
                root.cpuLast = { idle: idle, total: total }
            }
            const mem = {}
            for (const line of meminfo.text().split("\n")) {
                const m = line.match(/^(\w+):\s+(\d+)/)
                if (m) mem[m[1]] = Number(m[2]) * 1024
            }
            if (mem.MemTotal) { root.memUsed = mem.MemTotal - (mem.MemAvailable || 0); root.memShare = root.memUsed / mem.MemTotal }
            if (!df.running) df.running = true
        }
    }
    Process {
        id: df
        command: ["df", "--output=pcent", Quickshell.env("HOME")]
        stdout: StdioCollector { onStreamFinished: { const n = parseInt((text.split("\n")[1] || "").trim()); if (!isNaN(n)) root.disk = n / 100 } }
    }

    // ================================================================== The grid
    readonly property int columns: 12
    /// What each kind may be: its size at first and its limits, in cells
    readonly property var kinds: ({
        glados: { title: "GLaDOS", x: 0, y: 0, w: 6, h: 3, minW: 4, minH: 2, maxW: 12, maxH: 6 },
        todos: { title: "To-dos", x: 6, y: 0, w: 3, h: 5, minW: 2, minH: 2, maxW: 6, maxH: 8 },
        today: { title: "Today", x: 9, y: 0, w: 3, h: 5, minW: 2, minH: 2, maxW: 6, maxH: 8 },
        system: { title: "This machine", x: 0, y: 3, w: 3, h: 2, minW: 2, minH: 1, maxW: 6, maxH: 3 },
        staff: { title: "The staff", x: 3, y: 3, w: 3, h: 2, minW: 3, minH: 2, maxW: 12, maxH: 6 },
        board: { title: "", w: 3, h: 3, minW: 2, minH: 2, maxW: 8, maxH: 8 }
    })
    readonly property var fixedKinds: ["glados", "todos", "today", "system", "staff"]

    /// The tiles there are: { id, kind, title, plate, limits }
    property var specs: []
    /// Where they stand: [{ id, x, y, w, h, minW, ... }]
    property var layout: []
    /// While a tile is dragged or sized: where everything would stand
    property var preview: null
    property string held: ""
    /// What the file says: places by id, and the fixed tiles taken away
    property var saved: ({ tiles: {}, hidden: [] })
    property bool savedRead: false
    readonly property var ids: root.specs.map(s => s.id)

    function specOf(id) { return root.specs.find(s => s.id === id) || null }
    function placeOf(id) {
        const from = id === root.held || !root.preview ? root.layout : root.preview
        return from.find(t => t.id === id) || { x: 0, y: 0, w: 1, h: 1 }
    }

    function rebuild() {
        if (!root.savedRead) return
        const specs = []
        for (const k of root.fixedKinds)
            if (root.saved.hidden.indexOf(k) < 0) specs.push(Object.assign({ id: k, kind: k, plate: null }, root.kinds[k]))
        for (const p of root.plates)
            specs.push(Object.assign({}, root.kinds.board, { id: "board-" + p.id, kind: "board", plate: p, title: p.title,
                h: p.kind === "text" || p.kind === "item" ? 3 : 3 }))
        let layout = []
        // The places known first, then the new ones where there is room
        for (const s of specs) {
            // Known places first; a fixed tile never placed has its place in the first layout
            const at = root.saved.tiles[s.id] || root.layout.find(t => t.id === s.id)
                || (s.kind !== "board" && Object.keys(root.saved.tiles).length === 0 && root.layout.length === 0 ? s : null)
            if (at) layout.push({ id: s.id, x: at.x, y: at.y, w: at.w, h: at.h, minW: s.minW, minH: s.minH, maxW: s.maxW, maxH: s.maxH })
        }
        layout = Grid.settle(layout, root.columns)
        for (const s of specs) {
            if (layout.some(t => t.id === s.id)) continue
            const at = Grid.free(layout, s.w, s.h, root.columns)
            layout.push({ id: s.id, x: at.x, y: at.y, w: s.w, h: s.h, minW: s.minW, minH: s.minH, maxW: s.maxW, maxH: s.maxH })
        }
        root.specs = specs
        root.layout = layout
    }
    function save() {
        const tiles = {}
        for (const t of root.layout) tiles[t.id] = { x: t.x, y: t.y, w: t.w, h: t.h }
        root.saved = { tiles: tiles, hidden: root.saved.hidden }
        file.setText(JSON.stringify(root.saved, null, 2) + "\n")
    }
    function removeTile(id) {
        const s = root.specOf(id)
        if (!s) return
        if (s.kind === "board") {
            assistant.call("board_remove", { id: s.plate.id }, () => root.load())
            root.plates = root.plates.filter(p => p.id !== s.plate.id)
        } else root.saved = { tiles: root.saved.tiles, hidden: root.saved.hidden.concat([id]) }
        root.layout = Grid.compact(root.layout.filter(t => t.id !== id), null)
        root.rebuild()
        root.save()
    }
    function addTile(kind) {
        root.saved = { tiles: root.saved.tiles, hidden: root.saved.hidden.filter(k => k !== kind) }
        root.rebuild()
        root.save()
    }
    function reset() {
        root.saved = { tiles: {}, hidden: [] }
        root.layout = []
        root.rebuild()
        root.save()
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/aperture-grid.json"
        printErrors: false
        atomicWrites: true
        // GLaDOS arranges too (desktop_arrange in strix-assistant): she writes the file with the
        // tile she moved, and it is applied as if it had been dragged, the others making room
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let j
            try { j = JSON.parse(text()) } catch (e) { j = {} }
            const hidden = Array.isArray(j.hidden) ? j.hidden : []
            if (!root.savedRead) {
                root.saved = { tiles: j.tiles || {}, hidden: hidden }
                root.savedRead = true
                root.rebuild()
                return
            }
            // Our own writes carry no mark: nothing to do
            if (!j.moved) return
            const id = j.moved, to = (j.tiles || {})[id]
            root.saved = { tiles: Object.assign({}, root.saved.tiles, j.tiles || {}), hidden: hidden }
            root.rebuild()
            if (to && root.layout.some(t => t.id === id)) {
                let next = Grid.resize(root.layout, id, to.w, to.h, root.columns)
                const at = next.find(t => t.id === id)
                next = Grid.move(next, id, to.x === undefined ? at.x : to.x, to.y === undefined ? at.y : to.y, root.columns)
                root.layout = next
            }
            root.save()
        }
        // No file yet: write the first layout, so there is one to watch
        onLoadFailed: { root.savedRead = true; root.rebuild(); root.save() }
    }

    // ================================================================== The keys of Aperture
    Connections {
        target: Desks
        function onPressed(key) {
            if (!root.open) return
            const arg = key.arg || ""
            if (key.act === "ask") root.askRequested()
            else if (key.act === "open") {
                const order = root.layout.slice().sort((a, b) => a.y - b.y || a.x - b.x)
                const t = order[parseInt(arg) - 1]
                if (t) root.expanded = t.id
            } else if (key.act === "back") {
                if (root.expanded !== "") root.expanded = ""
                else Desks.apertureOpen = false
            } else if (key.act === "question") { if (root.pending.length > 0) root.decide(true) }
            else if (key.act === "replay") root.load()
        }
    }
    onOpenChanged: if (!open) { root.expanded = ""; root.editing = false }

    // ================================================================== The sheet
    Presence { id: presence; open: root.open; leaveDuration: Theme.durBase }

    HyprlandFocusGrab {
        windows: [overlay]
        active: root.open
        onCleared: Desks.apertureOpen = false
    }

    PanelWindow {
        id: overlay
        visible: presence.present
        // The screen in front when it comes down
        screen: Desks.apertureScreen
        WlrLayershell.namespace: "strix-aperture"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * 0.8 * presence.shown)

        MouseArea { anchors.fill: parent; onClicked: Desks.apertureOpen = false }
        Shortcut {
            sequence: "Escape"
            enabled: root.open
            onActivated: {
                if (root.expanded !== "") root.expanded = ""
                else if (root.editing) root.editing = false
                else Desks.apertureOpen = false
            }
        }

        Rectangle {
            id: sheet
            readonly property real gap: Theme.space4
            width: Math.min(parent.width - 2 * gap, 1720)
            height: parent.height - 2 * gap
            x: (parent.width - width) / 2
            // It comes down from above the screen
            y: gap - (height + 2 * gap) * (1 - presence.shown)
            radius: Theme.radiusLg
            color: Theme.surface
            border.width: Theme.lineHair
            border.color: Theme.border
            clip: true
            // A click on it stays on it
            MouseArea { anchors.fill: parent; onClicked: {} }

            // ---------------------------------------------------------- Head
            Item {
                id: headBar
                x: Theme.space5
                y: Theme.space4
                width: parent.width - 2 * Theme.space5
                height: Theme.control + Theme.space2
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.space3
                    Label { textStyle: "title"; text: "Aperture" }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.textMuted
                        text: Qt.formatDateTime(clock.date, "dddd d MMMM · HH:mm")
                    }
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: Theme.space2
                    // GLaDOS put a plate: say so, with the way back
                    Row {
                        visible: !!root.placed
                        spacing: Theme.space2
                        anchors.verticalCenter: parent.verticalCenter
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.accent
                            text: root.placed ? "GLaDOS put “" + root.placed.title + "” here" : ""
                        }
                        Button {
                            text: "Undo"
                            variant: "quiet"
                            onClicked: { if (root.placed) root.removeTile("board-" + root.placed.id); root.placed = null }
                        }
                    }
                    // Arranging: what was taken away comes back here
                    Repeater {
                        model: root.editing ? root.fixedKinds.filter(k => root.saved.hidden.indexOf(k) >= 0) : []
                        Button {
                            required property string modelData
                            iconName: "plus"
                            text: root.kinds[modelData].title
                            variant: "quiet"
                            onClicked: root.addTile(modelData)
                        }
                    }
                    Button {
                        visible: root.editing
                        text: "Reset"
                        variant: "quiet"
                        onClicked: root.reset()
                    }
                    Button {
                        iconName: root.editing ? "check" : "pencil"
                        text: root.editing ? "Done" : "Arrange"
                        variant: root.editing ? "primary" : "quiet"
                        onClicked: root.editing = !root.editing
                    }
                    IconButton { iconName: "x"; onClicked: Desks.apertureOpen = false }
                }
            }

            // ---------------------------------------------------------- Grid
            Flickable {
                id: scroller
                x: Theme.space5
                y: headBar.y + headBar.height + Theme.space4
                width: parent.width - 2 * Theme.space5
                height: parent.height - y - Theme.space5
                contentHeight: board.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: root.held === "" && contentHeight > height

                Item {
                    id: board
                    readonly property real gap: Theme.space3
                    readonly property real cellW: (width - (root.columns - 1) * gap) / root.columns
                    // Cells a little wider than high; a row never smaller than a list row and a head
                    readonly property real cellH: Math.round(Math.max(72, Math.min(112, cellW * 0.78)))
                    readonly property int rows: Grid.rows(root.preview || root.layout) + (root.editing ? 2 : 0)
                    width: scroller.width
                    height: Math.max(scroller.height, rows * (cellH + gap))

                    // Arranging: the cells show through
                    Item {
                        visible: root.editing
                        anchors.fill: parent
                        Repeater {
                            model: root.editing ? root.columns * board.rows : 0
                            Rectangle {
                                required property int index
                                x: (index % root.columns) * (board.cellW + board.gap)
                                y: Math.floor(index / root.columns) * (board.cellH + board.gap)
                                width: board.cellW
                                height: board.cellH
                                radius: Theme.radiusMd
                                color: "transparent"
                                border.width: Theme.lineHair
                                border.color: Theme.alpha(Theme.border, 0.6)
                            }
                        }
                    }

                    // Where the held tile lands
                    Rectangle {
                        readonly property var at: root.held !== "" && root.preview ? root.preview.find(t => t.id === root.held) : null
                        visible: !!at
                        x: at ? at.x * (board.cellW + board.gap) : 0
                        y: at ? at.y * (board.cellH + board.gap) : 0
                        width: at ? at.w * board.cellW + (at.w - 1) * board.gap : 0
                        height: at ? at.h * board.cellH + (at.h - 1) * board.gap : 0
                        radius: Theme.radiusLg
                        color: Theme.alpha(Theme.accent, 0.12)
                        border.width: Theme.lineBold
                        border.color: Theme.accent
                        Behavior on x { NumberAnimation { duration: Theme.durFast } }
                        Behavior on y { NumberAnimation { duration: Theme.durFast } }
                        Behavior on width { NumberAnimation { duration: Theme.durFast } }
                        Behavior on height { NumberAnimation { duration: Theme.durFast } }
                    }

                    Repeater {
                        id: tiles
                        model: root.ids
                        ApTile {
                            required property string modelData
                            readonly property string tileId: modelData
                            ap: root
                            spec: root.specOf(modelData) || { title: "", kind: "" }
                            place: root.placeOf(modelData)
                            cellW: board.cellW
                            cellH: board.cellH
                            gap: board.gap
                            editing: root.editing
                            number: {
                                const order = root.layout.slice().sort((a, b) => a.y - b.y || a.x - b.x)
                                return order.findIndex(t => t.id === modelData) + 1
                            }
                            onGrabbed: { root.held = modelData; root.preview = root.layout }
                            onDragged: (px, py) => root.preview = Grid.move(root.layout, modelData,
                                px / (board.cellW + board.gap), py / (board.cellH + board.gap), root.columns)
                            onSized: (pw, ph) => root.preview = Grid.resize(root.layout, modelData,
                                (pw + board.gap) / (board.cellW + board.gap), (ph + board.gap) / (board.cellH + board.gap), root.columns)
                            onReleased: {
                                if (root.preview) root.layout = root.preview
                                root.preview = null
                                root.held = ""
                                root.save()
                            }
                            onExpand: root.expanded = modelData
                            onRemove: root.removeTile(modelData)
                        }
                    }
                }
            }

            // ---------------------------------------------------------- Detail
            Item {
                id: detailLayer
                anchors.fill: parent
                visible: value > 0
                property real value: root.expanded !== "" ? 1 : 0
                Behavior on value { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }

                /// Where the tile stood when it opened, in this layer
                property rect from: Qt.rect(0, 0, 0, 0)
                property string showing: ""
                Connections {
                    target: root
                    function onExpandedChanged() {
                        if (root.expanded === "") return
                        detailLayer.showing = root.expanded
                        for (let i = 0; i < tiles.count; i++) {
                            const t = tiles.itemAt(i)
                            if (t && t.tileId === root.expanded) {
                                const p = t.mapToItem(detailLayer, 0, 0)
                                detailLayer.from = Qt.rect(p.x, p.y, t.width, t.height)
                            }
                        }
                    }
                }
                readonly property rect to: {
                    const w = Math.min(width - 2 * Theme.space7, 960), h = Math.min(height - 2 * Theme.space6, 760)
                    return Qt.rect((width - w) / 2, (height - h) / 2, w, h)
                }
                function mix(a, b) { return a + (b - a) * detailLayer.value }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.alpha(Theme.scrim, Theme.scrim.a * 0.7 * detailLayer.value)
                    MouseArea { anchors.fill: parent; enabled: root.expanded !== ""; onClicked: root.expanded = "" }
                }
                Rectangle {
                    id: card
                    x: detailLayer.mix(detailLayer.from.x, detailLayer.to.x)
                    y: detailLayer.mix(detailLayer.from.y, detailLayer.to.y)
                    width: detailLayer.mix(detailLayer.from.width, detailLayer.to.width)
                    height: detailLayer.mix(detailLayer.from.height, detailLayer.to.height)
                    radius: Theme.radiusLg
                    color: Theme.surfaceRaised
                    border.width: Theme.lineHair
                    border.color: Theme.borderStrong
                    clip: true
                    MouseArea { anchors.fill: parent; onClicked: {} }

                    readonly property var spec: root.specOf(detailLayer.showing)
                    Label {
                        id: detailTitle
                        x: Theme.space5
                        y: Theme.space4
                        width: parent.width - 2 * Theme.space5 - Theme.control
                        textStyle: "heading"
                        elide: Text.ElideRight
                        text: card.spec ? card.spec.title : ""
                    }
                    IconButton {
                        anchors { right: parent.right; rightMargin: Theme.space3; verticalCenter: detailTitle.verticalCenter }
                        iconName: "x"
                        onClicked: root.expanded = ""
                    }
                    Loader {
                        x: Theme.space5
                        y: detailTitle.y + detailTitle.height + Theme.space3
                        width: parent.width - 2 * Theme.space5
                        height: parent.height - y - Theme.space5
                        // The content comes in once the card has grown, so nothing reflows on the way
                        opacity: Math.max(0, detailLayer.value * 2 - 1)
                        active: !!card.spec
                        sourceComponent: ApContent {
                            ap: root
                            tile: Object.assign({}, card.spec, { w: 12, h: 8 })
                            detail: true
                        }
                    }
                }
            }
        }
    }
}
