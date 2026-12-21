// What Aperture knows and where its figures stand (Aperture.qml draws it with ApSheet): GLaDOS
// through strix-assistant (the to-dos, the calendar, the staff, her board, the facility with its
// incidents, what she answers and what waits for a yes), this machine from /proc, and the grid
// of figures with its file ~/.config/strix/aperture-grid.json. Nothing here draws.
//
// The grid has 12 columns and, on the slide, 8 rows; a figure has a size in whole cells inside its
// limits. The slide (ApSheet) says which cells are its own (where GLaDOS and the core hang, the
// title): no figure stands there. The building takes what the figures leave, and asks only that
// they leave it enough (ApGrid.house). Arranging drags and sizes them, the others make room in
// whole cells or trade places (ApGrid.js). GLaDOS arranges too (desktop_arrange in
// strix-assistant): she writes the file with the figure she moved. One press tidies everything
// back onto the first layout.
import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import Strix.Shell
import "ApGrid.js" as Grid

Scope {
    id: root

    /// The sheet is down: only then is anything asked
    property bool open: false
    property bool editing: false
    /// The figure whose detail is open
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
    /// The facility: every machine of the inventory with what Beszel says about it, and the
    /// incidents that are open
    property var assets: []
    property var incidents: []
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
    /// The icon of the design system each voice wears: the one of the work it speaks for
    readonly property var personas: ({
        glados: "glados", wheatley: "news", anxiety: "watchdog", anger: "alerts", morality: "watchdog",
        curiosity: "news", space: "backup", adventure: "deploy", turrets: "alerts", atlas: "deploy", pbody: "monitor"
    })
    /// How a voice feels about what it says: calm, alert, pleased or curious. While the stage
    /// says a line of it, the mood of that line.
    function moodOf(channel) {
        if (ApStage.caption !== null && ApStage.caption.who === channel && ApStage.caption.mood) return ApStage.caption.mood
        return ["anger", "turrets", "anxiety"].indexOf(channel) >= 0 ? "alert"
            : ["wheatley", "adventure", "atlas", "pbody"].indexOf(channel) >= 0 ? "pleased"
            : ["curiosity", "space"].indexOf(channel) >= 0 ? "curious" : "calm"
    }
    /// Livio's own icons of the staff, where import.sh of ApertureAssets put them: a picture per
    /// voice (wheatley.png) and, where there is one, per voice and mood (anger-alert.png)
    property string icons: ""
    /// The QML file of the core's figure in three dimensions, or nothing: the face in the
    /// note of the staff (the slide says where it is)
    property string coreModel: ""
    FolderListModel { id: iconFiles; folder: root.icons === "" ? "" : "file://" + root.icons; nameFilters: ["*.png"]; showDirs: false }
    function iconOf(channel, mood) {
        let plain = ""
        for (let i = 0; i < iconFiles.count; i++) {
            const name = iconFiles.get(i, "fileName")
            if (name === channel + "-" + mood + ".png") return iconFiles.get(i, "fileUrl")
            if (name === channel + ".png") plain = iconFiles.get(i, "fileUrl")
        }
        return plain
    }

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property string greeting: {
        const h = clock.date.getHours()
        return h >= 5 && h < 12 ? "Good morning." : h >= 12 && h < 18 ? "Good afternoon." : "Good evening."
    }
    readonly property string summary: {
        if (!root.signedIn) return "Not signed in. Super A opens the sidebar for that."
        const parts = []
        if (root.incidents.length > 0) parts.push(root.incidents.length + (root.incidents.length === 1 ? " incident is open" : " incidents are open"))
        parts.push(root.todos.length === 0 ? "No to-do is open" : root.todos.length + (root.todos.length === 1 ? " to-do is open" : " to-dos are open"))
        parts.push(root.today.length === 0 ? "nothing in the calendar today" : root.today.length + (root.today.length === 1 ? " appointment today" : " appointments today"))
        if (root.staff.length > 0) parts.push(root.staff.length + " from the staff")
        const said = parts.join(", ") + "."
        return said.charAt(0).toUpperCase() + said.slice(1)
    }

    // ================================================================== What is announced
    /// What hangs down as an alert: the open incidents, and this machine's disk when it fills
    readonly property var alerts: {
        const out = []
        // Each says it in its own words (ApCast): the facts are the same
        const percent = Math.round(root.disk * 100)
        if (root.disk >= 0.9) out.push({ id: "disk", who: "space",
            text: ApCast.says("space", "disk", { percent: percent }, percent, "The disk of this machine is " + percent + " percent full.") })
        for (const i of root.incidents) {
            const title = String(i.title || "").replace(/[.!]+$/, ""), number = parseInt(String(i.key || "").replace(/\D/g, "")) || title.length
            out.push({ id: "inc-" + (i.key || i.title), who: "anger",
                text: ApCast.says("anger", "incident", { title: title, key: i.key || "" }, number, (i.key ? i.key + ". " : "") + title + ".") })
        }
        return out
    }
    /// The alerts and messages of the staff that were there already; null until the first load
    /// is over (`settled`)
    property var announced: null
    property bool settled: false
    /// Says what is new since the last look: an alert, a message of the staff. Nothing at the
    /// first load: what was there before the session is not news.
    /// News came while Livio played (Play): said in one line when the game is over
    property bool missed: false
    function announce() {
        if (!root.settled) return
        const now = root.alerts.map(a => a.id).concat(root.staff.map(m => "msg-" + m.id))
        if (root.announced === null) { root.announced = now; return }
        if (Play.active && !root.open) { root.missed = true; return }
        const cues = []
        for (const a of root.alerts)
            if (root.announced.indexOf(a.id) < 0) cues.push({ scene: "say", who: a.who, text: a.text, mood: "alert" })
        for (const m of root.staff)
            if (root.announced.indexOf("msg-" + m.id) < 0) cues.push({ scene: "say", who: m.channel || "glados", text: m.text || "", mood: "calm" })
        root.announced = now
        const after = root.missed
        root.missed = false
        // After a game, one line of GLaDOS instead of everyone at once
        if (after && cues.length > 1) {
            const newest = cues[cues.length - 1]
            const text = "While you played, " + cues.length + " things came in. The newest: " + newest.text
            ApStage.play([{ scene: "say", who: "glados", text: text.length > 220 ? text.slice(0, 219) + "…" : text, mood: "calm" }])
            return
        }
        // Not a queue of old news: the newest three
        if (cues.length > 0) ApStage.play(cues.slice(-3))
    }
    Timer { id: announceSoon; interval: 1200; onTriggered: root.announce() }
    // The answers of the first load come one by one: a moment after the last of them, what is
    // there counts as known
    Timer { id: settle; interval: 2500; onTriggered: { root.settled = true; root.announce() } }
    onAlertsChanged: announceSoon.restart()
    onStaffChanged: announceSoon.restart()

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
            assistant.call("homelab", {}, list => root.assets = (list || []).filter(a => a.status !== "retired"))
            assistant.call("items", { kind: "incident", status: "open", limit: 50 }, list => {
                root.incidents = list || []
                if (!root.settled) settle.restart()
            })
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
    // While the sheet is up the lab is still listened to: twice a minute its open incidents and
    // what the staff has to say are asked for, and the disk of this machine is measured. What
    // is new is announced (announce()), and who says it comes down on the desktop (ApAnnouncer)
    function watch() {
        if (!df.running) df.running = true
        assistant.call("status", {}, r => {
            root.signedIn = !!(r && r.signed_in)
            if (!root.signedIn) return
            assistant.call("messages", { limit: 50 }, list => root.staff = (list || []).filter(m => !m.acked_at))
            assistant.call("items", { kind: "incident", status: "open", limit: 50 }, list => {
                root.incidents = list || []
                if (!root.settled) settle.restart()
            })
        })
    }
    Timer { interval: 30000; running: !root.open && !Play.active; repeat: true; triggeredOnStart: true; onTriggered: root.watch() }
    Timer { id: placedTimer; interval: 12000; onTriggered: root.placed = null }

    // This machine
    property real cpu: 0
    property var cpuLast: null
    property real memUsed: 0
    property real memShare: 0
    property real disk: 0
    /// More of it, for the detail of its note: the cores, the load of the last minute, memory,
    /// swap and the disk of the home directory in bytes, the seconds it runs, and its kernel
    property int cores: 0
    property real loadAverage: 0
    property real memTotal: 0
    property real swapUsed: 0
    property real swapTotal: 0
    property real diskUsed: 0
    property real diskTotal: 0
    property real upSeconds: 0
    property string kernel: ""
    FileView { id: stat; path: "/proc/stat"; printErrors: false }
    FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false }
    FileView { id: loadavg; path: "/proc/loadavg"; printErrors: false }
    FileView { id: uptime; path: "/proc/uptime"; printErrors: false }
    FileView { id: release; path: "/proc/sys/kernel/osrelease"; printErrors: false }
    Timer {
        interval: 2000
        running: root.open
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stat.reload()
            meminfo.reload()
            loadavg.reload()
            uptime.reload()
            root.cores = stat.text().split("\n").filter(l => /^cpu\d+ /.test(l)).length
            root.loadAverage = parseFloat(loadavg.text()) || 0
            root.upSeconds = parseFloat(uptime.text()) || 0
            root.kernel = release.text().trim()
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
            if (mem.MemTotal) { root.memUsed = mem.MemTotal - (mem.MemAvailable || 0); root.memShare = root.memUsed / mem.MemTotal; root.memTotal = mem.MemTotal }
            root.swapTotal = mem.SwapTotal || 0
            root.swapUsed = root.swapTotal - (mem.SwapFree || 0)
            if (!df.running) df.running = true
        }
    }
    Process {
        id: df
        command: ["df", "-B1", "--output=pcent,used,size", Quickshell.env("HOME")]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = (text.split("\n")[1] || "").trim().split(/\s+/)
                const n = parseInt(f[0])
                if (isNaN(n)) return
                root.disk = n / 100
                root.diskUsed = Number(f[1]) || 0
                root.diskTotal = Number(f[2]) || 0
            }
        }
    }

    // ================================================================== The grid
    readonly property int columns: 12
    /// What each kind may be: its size at first and its limits, in cells. The smallest is the
    /// smallest at which its content still holds, looked at on every screen: two columns are
    /// too narrow for any of them (the first words break, the figures leave the note); the day
    /// in two rows is its clock and what comes next, without the rail.
    readonly property var kinds: ({
        todos: { title: "To-dos", x: 0, y: 4, w: 3, h: 4, minW: 3, minH: 2, maxW: 6, maxH: 8 },
        today: { title: "Today", x: 9, y: 2, w: 3, h: 3, minW: 3, minH: 2, maxW: 6, maxH: 8 },
        system: { title: "This machine", x: 6, y: 0, w: 3, h: 3, minW: 3, minH: 2, maxW: 6, maxH: 4 },
        facility: { title: "The facility", x: 3, y: 0, w: 3, h: 1, minW: 3, minH: 1, maxW: 12, maxH: 8 },
        staff: { title: "The staff", x: 3, y: 6, w: 3, h: 2, minW: 3, minH: 2, maxW: 12, maxH: 6 },
        board: { title: "", w: 3, h: 3, minW: 3, minH: 2, maxW: 8, maxH: 8 }
    })
    readonly property var fixedKinds: ["todos", "today", "system", "facility", "staff"]
    /// The sheet this file was written for: an older file has places of a grid that is gone
    readonly property int sheet: 5

    /// The tiles there are: { id, kind, title, plate, limits }
    property var specs: []
    /// Where they stand: [{ id, x, y, w, h, minW, ... }]
    property var layout: []
    /// What the slide takes itself and how many rows it has ({ blocked, rows, fixed, house },
    /// ApGrid.js): the sheet says it; null where there is no sheet. `fixed` and `blocked` are
    /// where GLaDOS and the core hang and the title, `house` what the building asks of the notes.
    property var slide: null
    /// The slide without what the building asks: what a layout that was chosen keeps clear of
    readonly property var frame: root.slide ? { blocked: root.slide.fixed, rows: root.slide.rows } : null
    /// Where the tiles stand on the slide: the layout, with any tile that would stand on the
    /// slide's own things moved to the nearest free cells. The layout itself keeps the places
    /// that were chosen.
    readonly property var shown: root.slide ? Grid.settle(root.layout, root.columns, root.slide) : root.layout
    /// While a tile is dragged or sized: where everything would stand
    property var preview: null
    property string held: ""
    /// What the file says: places by id, and the fixed tiles taken away
    property var saved: ({ tiles: {}, hidden: [] })
    property bool savedRead: false
    readonly property var ids: root.specs.map(s => s.id)

    /// The number of a figure, in reading order: FIG. 1 is the first
    function numberOf(id) {
        return root.shown.slice().sort((a, b) => a.y - b.y || a.x - b.x).findIndex(t => t.id === id) + 1
    }
    function close() { root.expanded = ""; root.editing = false }
    onOpenChanged: if (!open) root.close()
    function specOf(id) { return root.specs.find(s => s.id === id) || null }
    function placeOf(id) {
        // The held one too: it goes from cell to cell where it would land
        const from = root.preview || root.shown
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
            // Within its limits as they are now, whatever the file says
            if (at) layout.push({ id: s.id, x: at.x, y: at.y, w: Math.max(s.minW, Math.min(s.maxW, at.w)), h: Math.max(s.minH, Math.min(s.maxH, at.h)),
                minW: s.minW, minH: s.minH, maxW: s.maxW, maxH: s.maxH })
        }
        layout = Grid.settle(layout, root.columns, root.frame)
        for (const s of specs) {
            if (layout.some(t => t.id === s.id)) continue
            // A note brought back goes to its first place where that is free, else where there is room
            const home = { id: s.id, x: s.x, y: s.y, w: s.w, h: s.h }
            const back = s.kind !== "board" && root.slide && Grid.fits(home, layout, root.columns, root.slide) && Grid.roomy(layout.concat([home]), root.slide)
            const at = back ? home : Grid.room(layout, s, root.columns, root.slide)
            layout.push({ id: s.id, x: at.x, y: at.y, w: at.w, h: at.h, minW: s.minW, minH: s.minH, maxW: s.maxW, maxH: s.maxH })
        }
        root.specs = specs
        root.layout = layout
    }
    function save() {
        const tiles = {}
        for (const t of root.layout) tiles[t.id] = { x: t.x, y: t.y, w: t.w, h: t.h }
        root.saved = { tiles: tiles, hidden: root.saved.hidden }
        file.setText(JSON.stringify({ sheet: root.sheet, tiles: tiles, hidden: root.saved.hidden }, null, 2) + "\n")
    }
    /// A tile goes where `to` says ({ x, y, w, h }, each may be missing) as if it had been
    /// dragged: the others make room
    function arrange(id, to) {
        const tile = root.shown.find(t => t.id === id)
        if (to && tile) {
            let next = Grid.resize(root.shown, id, to.w === undefined ? tile.w : to.w, to.h === undefined ? tile.h : to.h, root.columns, root.slide)
            const at = next.find(t => t.id === id)
            next = Grid.move(next, id, to.x === undefined ? at.x : to.x, to.y === undefined ? at.y : to.y, root.columns, root.slide)
            root.layout = next
            root.arranged(id)
        }
        root.save()
    }
    /// A tile was put somewhere by GLaDOS or by tidying: the sheet shows it landing
    signal arranged(string id)
    /// Whether anything stands elsewhere than in the first layout (what `tidy` restores)
    readonly property bool untidy: root.savedRead && root.specs.length > 0 && !Grid.same(root.layout, root.first(root.specs))
    /// The first layout for these tiles: every note at its first place and size, GLaDOS's plates
    /// where there is room, in the order she put them
    function first(specs) {
        let layout = []
        for (const s of specs)
            if (s.kind !== "board") layout.push({ id: s.id, x: s.x, y: s.y, w: s.w, h: s.h, minW: s.minW, minH: s.minH, maxW: s.maxW, maxH: s.maxH })
        layout = Grid.settle(layout, root.columns, root.frame)
        for (const s of specs)
            if (s.kind === "board") {
                const at = Grid.room(layout, s, root.columns, root.slide)
                layout.push({ id: s.id, x: at.x, y: at.y, w: at.w, h: at.h, minW: s.minW, minH: s.minH, maxW: s.maxW, maxH: s.maxH })
            }
        return layout
    }
    /// Everything back on the first layout, whoever moved it; what was taken off stays off
    function tidy() {
        const before = root.shown
        root.layout = root.first(root.specs)
        root.preview = null
        for (const t of root.shown) {
            const was = before.find(o => o.id === t.id)
            if (!was || was.x !== t.x || was.y !== t.y || was.w !== t.w || was.h !== t.h) root.arranged(t.id)
        }
        root.save()
    }
    Connections {
        target: ApStage
        function onArranged(cue) { root.arrange(String(cue.tile || ""), cue) }
    }

    function removeTile(id) {
        const s = root.specOf(id)
        if (!s) return
        if (s.kind === "board") {
            assistant.call("board_remove", { id: s.plate.id }, () => root.load())
            root.plates = root.plates.filter(p => p.id !== s.plate.id)
        } else root.saved = { tiles: root.saved.tiles, hidden: root.saved.hidden.concat([id]) }
        root.layout = root.slide ? root.layout.filter(t => t.id !== id) : Grid.compact(root.layout.filter(t => t.id !== id), null)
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
                root.savedRead = true
                // The places of the sheet before this one do not fit: it starts as drawn
                if (j.sheet !== root.sheet) { root.rebuild(); root.save(); return }
                root.saved = { tiles: j.tiles || {}, hidden: hidden }
                root.rebuild()
                return
            }
            // Our own writes carry no mark: nothing to do
            if (!j.moved) return
            const id = j.moved, to = (j.tiles || {})[id]
            root.saved = { tiles: Object.assign({}, root.saved.tiles, j.tiles || {}), hidden: hidden }
            root.rebuild()
            root.arrange(id, to)
        }
        // No file yet: write the first layout, so there is one to watch
        onLoadFailed: { root.savedRead = true; root.rebuild(); root.save() }
    }
}
