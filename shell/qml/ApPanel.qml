// The panel of a machine of the building (ApSheet): a click on its box opens it beside the box,
// as the puzzle maker of Portal 2 opens the menu of an item, and it is drawn as the dialogs of the
// game are, with their own pieces (ApTiles, ApMenuRow, ApMenuButton), their sizes in proportion to
// each other, and its tiles turn over from page to page (ApFlip). All that is done to a container
// of Incus is done here (ApInstances): what there is to do beside how the machine is, a question
// before anything that interrupts it, its snapshots, the last lines of its journal.
// The keys: up and down choose, Return does it, Escape goes one step back.
import QtQuick
import QtQuick.Controls.Basic
import Quickshell

Item {
    id: panel

    /// The machine it is open for, or nothing
    property string name: ""
    /// The box of the machine on the slide, and the room the panel may stand in
    property rect box
    property rect room
    signal closed()
    /// Something opened that is a window of its own: the sheet makes way
    signal windowed()

    readonly property bool open: name !== ""
    /// What it shows stays while it fades
    property string shown: ""
    onNameChanged: {
        ApInstances.watched = name
        if (name === "") return
        shown = name
        flip.turn(() => { page = "state"; wanted = ""; moved = false; at = Math.max(0, first()) }, false, true)
        ApStage.sound("menu-flip")
        forceActiveFocus()
    }
    readonly property var it: ApInstances.find(shown)
    readonly property string status: it ? String(it.status) : ""
    readonly property bool runs: status === "Running"
    readonly property bool frozen: status === "Frozen"
    readonly property bool working: ApInstances.busy !== null
    readonly property bool working1: working && ApInstances.busy.name === shown

    // ------------------------------------------------------------------ What there is to do
    /// `asks` is the question before it, as what is said under "Restart DEG-GIT-01?"
    readonly property var entries: {
        const out = [], stops = "What runs in it is gone until it is back."
        // One that stands still is most likely opened to get it going again
        if (status === "Stopped") out.push({ id: "start", text: "Start", hint: "It starts up as after a boot" }, { line: true })
        if (frozen) out.push({ id: "resume", text: "Resume", hint: "It goes on where it stood" }, { line: true })
        if (runs) out.push({ id: "shell", text: "Shell", hint: "A terminal inside it, as root" }, { id: "log", text: "Log", hint: "The last lines of its journal" })
        out.push({ id: "snapshots", text: "Snapshots", hint: "Take one, go back to one, delete one" })
        out.push({ id: "web", text: "Web interface", hint: "Its page in the interface of its server" })
        if (runs || frozen) out.push({ line: true })
        if (runs) {
            out.push({ id: "restart", text: "Restart", asks: stops + " That takes a few seconds." })
            out.push({ id: "freeze", text: "Freeze", asks: "It stops where it is, keeps its memory and answers nobody until it is resumed." })
            out.push({ id: "stop", text: "Shut down", asks: "It shuts down in order and stays off until it is started again. What runs in it is gone until then." })
        }
        if (runs || frozen) out.push({ id: "kill", text: "Force off", asks: "The plug is pulled. What it has not written yet is lost. Only for a machine that no longer shuts down." })
        return out
    }
    readonly property var verbs: ({ start: "Starting", stop: "Shutting down", kill: "Pulling the plug", restart: "Restarting", freeze: "Freezing", resume: "Resuming", snapshot: "Taking a snapshot", restore: "Going back", forget: "Deleting the snapshot" })

    /// The line that is chosen, and what the right side shows: state, ask, snapshots or log
    property int at: 0
    /// It was chosen by hand; until then it is the first there is
    property bool moved: false
    property string page: "state"
    /// What the question is about: the id of an entry, or restore or forget with a snapshot
    property string wanted: ""
    property string snapshot: ""
    readonly property var entry: entries[at] || null
    function first() { return entries.findIndex(e => !e.line && !e.off) }
    function able(e) { return !!e && !e.line && !e.off && (!panel.working || ["shell", "log", "web", "snapshots"].indexOf(e.id) >= 0) }
    function step(by) {
        for (let i = 1; i <= entries.length; i++) {
            const n = (at + by * i + entries.length * i) % entries.length
            if (!entries[n].line && !entries[n].off) { point(n); return }
        }
    }
    function point(n) {
        if (at === n && moved) return
        at = n
        moved = true
        ApStage.sound("menu-focus")
    }
    /// To another page: the tiles of the dialog turn over
    function go(to, back, change) {
        flip.turn(() => { if (change) change(); page = to }, back)
        ApStage.sound("menu-flip")
    }
    onEntriesChanged: if (!moved || !entries[at] || entries[at].line || entries[at].off) at = Math.max(0, first())

    function choose(e) {
        if (!able(e)) { ApStage.sound("menu-invalid"); return }
        ApStage.sound("menu-accept")
        if (e.id === "shell") { ApInstances.shell(shown); panel.windowed() }
        else if (e.id === "web") { ApInstances.web(shown); panel.windowed() }
        else if (e.id === "log") { ApInstances.log(shown); go("log") }
        else if (e.id === "snapshots") go("snapshots")
        else if (e.asks) ask(e.id, "")
        else ApInstances.act(e.id, shown)
    }
    function ask(what, snap) { go("ask", false, () => { wanted = what; snapshot = snap }) }
    function confirm() {
        if (page !== "ask" || working) return
        ApStage.sound("menu-accept")
        const what = wanted, snap = snapshot
        go(what === "restore" || what === "forget" ? "snapshots" : "state", true)
        ApInstances.act(what, shown, snap)
    }
    /// One step back: from a page to how the machine is; false when there is none left
    function back() {
        if (!open) return false
        ApStage.sound("menu-back")
        if (page === "ask" && (wanted === "restore" || wanted === "forget")) go("snapshots", true)
        else if (page !== "state") go("state", true)
        else panel.closed()
        return true
    }
    Keys.onUpPressed: step(-1)
    Keys.onDownPressed: step(1)
    Keys.onReturnPressed: page === "ask" ? confirm() : choose(entry)
    Keys.onEnterPressed: page === "ask" ? confirm() : choose(entry)
    Keys.onEscapePressed: back()

    /// What the question says
    readonly property string question: {
        const word = { restart: "Restart ", stop: "Shut Down ", kill: "Force Off ", freeze: "Freeze " }[wanted] || ""
        return word !== "" ? word + shown + "?" : wanted === "restore" ? "Go Back?" : wanted === "forget" ? "Delete Snapshot?" : ""
    }
    /// When the snapshot in question was taken
    readonly property string taken: { const s = it ? (it.snapshots || []).find(o => o.name === snapshot) : null; return s ? when(s.at) : snapshot }
    readonly property string explained: wanted === "restore" ? "The disk of " + shown + " is again as it was on " + taken + ". Everything written since is lost, and it restarts."
        : wanted === "forget" ? "The snapshot of " + taken + " is gone after that, and with it the way back to it." : (entries.find(e => e.id === wanted) || {}).asks || ""

    // ------------------------------------------------------------------ In words
    function size(bytes) {
        if (bytes === null || bytes === undefined) return "unknown"
        const g = bytes / 1073741824
        return g >= 10 ? Math.round(g) + " GiB" : g >= 0.95 ? g.toFixed(1) + " GiB" : Math.round(bytes / 1048576) + " MiB"
    }
    function since(at) {
        const s = (Date.now() - new Date(at).getTime()) / 1000
        if (!(s >= 0)) return ""
        const many = (n, w) => n + " " + w + (n === 1 ? "" : "s")
        return s < 90 ? "a minute" : s < 5400 ? many(Math.round(s / 60), "minute") : s < 129600 ? many(Math.round(s / 3600), "hour") : many(Math.round(s / 86400), "day")
    }
    function when(at) { const d = new Date(at); return isNaN(d) ? "" : Qt.formatDateTime(d, "ddd d MMM, HH:mm") }
    readonly property string told: {
        if (working1) return panel.verbs[ApInstances.busy.what] + " …"
        if (!it) return !ApInstances.asked ? "Asking its server …" : ApInstances.silent.length > 0 ? ApInstances.silent.join(" and ") + " does not answer." : "No server has it."
        const where = " on " + it.server + (it.addresses && it.addresses.length > 0 ? ", " + it.addresses[0] : "")
        return (runs && it.startedAt ? "Running for " + since(it.startedAt) : status) + where + "."
    }

    // ------------------------------------------------------------------ Where it stands
    /// Beside its box and never on it: to the right of it where there is room, else to the left.
    /// The box of the machine it was open for last is kept while it fades
    readonly property real gap: ApStyle.px(26)
    property rect beside
    onBoxChanged: if (box.width > 0) beside = box
    readonly property bool toRight: room.x + room.width - (beside.x + beside.width) >= width + gap
    readonly property real tile: ApStyle.px(70)
    readonly property int columns: 8
    readonly property int rows: 5
    width: columns * tile
    height: (rows + 1) * tile + ApStyle.px(45)
    x: toRight ? beside.x + beside.width + gap : Math.max(room.x, beside.x - gap - width)
    y: Math.max(room.y, Math.min(room.y + room.height - height, beside.y + beside.height / 2 - height * 0.35))
    visible: opacity > 0.01
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: panel.open ? 0 : 100 } }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }

    readonly property string headline: page === "ask" ? question : page === "log" ? "Log" : page === "snapshots" ? "Snapshots" : shown
    ApFlip {
        id: flip
        columns: panel.columns
        rows: panel.rows + 1
        tile: panel.tile
        ApTiles { columns: panel.columns; rows: panel.rows; tile: panel.tile; head: Math.min(panel.columns, Math.max(2, Math.ceil((title.implicitWidth + ApStyle.px(28)) / panel.tile))) }
        ApText {
            id: title
            x: ApStyle.px(14)
            anchors.verticalCenter: parent.top
            anchors.verticalCenterOffset: panel.tile / 2
            size: 37
            font.weight: Font.Bold
            color: "black"
            elide: Text.ElideNone
            text: ApStyle.whole(panel.headline)
        }

        // How it is, and what there is to do
        Item {
            visible: panel.page === "state"
            y: panel.tile
            width: parent.width
            height: panel.rows * panel.tile
            ApText {
                x: ApStyle.px(14)
                y: ApStyle.px(8)
                width: parent.width - 2 * x
                size: 19
                color: panel.status === "" || panel.runs || panel.working1 ? "#484848" : ApStyle.orangeText
                text: panel.told
            }
            Column {
                id: menu
                y: ApStyle.px(36)
                width: 3 * panel.tile
                Repeater {
                    model: panel.entries
                    Item {
                        id: line
                        required property var modelData
                        required property int index
                        width: menu.width
                        height: modelData.line ? ApStyle.px(9) : ApStyle.px(35)
                        ApMenuRow {
                            visible: !line.modelData.line
                            width: parent.width
                            choice: true
                            text: (line.modelData.text || "") + (panel.working1 && ApInstances.busy.what === line.modelData.id ? " …" : "")
                            chosen: panel.at === line.index
                            able: panel.able(line.modelData)
                            onPointed: panel.point(line.index)
                            onPressed: panel.choose(line.modelData)
                        }
                    }
                }
            }
            Column {
                id: facts
                x: 3 * panel.tile + ApStyle.px(6)
                y: menu.y
                width: parent.width - x
                ApMenuRow { width: facts.width; text: "Processor"; value: !panel.runs ? "" : panel.it.share === null ? "…" : Math.round(panel.it.share) + " %"; share: panel.runs && panel.it.share ? panel.it.share / 100 : 0 }
                ApMenuRow { width: facts.width; text: "Memory"; value: panel.it && panel.it.memory && panel.status !== "Stopped" ? panel.size(panel.it.memory) : ""; share: panel.it && panel.it.memoryLimit && panel.status !== "Stopped" ? panel.it.memory / panel.it.memoryLimit : 0 }
                ApMenuRow { width: facts.width; text: "Disk"; value: panel.it ? panel.size(panel.it.disk) : "" }
                ApMenuRow { width: facts.width; text: "Up since"; value: panel.runs && panel.it.startedAt ? panel.when(panel.it.startedAt) : "–" }
                ApMenuRow { width: facts.width; text: "Last snapshot"; value: { const s = panel.it ? panel.it.snapshots || [] : []; return s.length > 0 ? panel.when(s[s.length - 1].at) : panel.it ? "None" : "" } }
                ApMenuRow { width: facts.width; text: "Starts by itself"; value: !panel.it ? "" : panel.it.autostart === "false" ? "No" : "Yes" }
                ApText {
                    x: ApStyle.px(14)
                    width: facts.width - 2 * x
                    topPadding: ApStyle.px(8)
                    size: 18
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    color: ApInstances.failed !== "" ? ApStyle.orangeText : "#484848"
                    text: ApInstances.failed !== "" ? "That did not work: " + ApInstances.failed + "." : panel.entry && panel.entry.hint ? panel.entry.hint + "." : ""
                }
            }
        }

        // The question before what interrupts it, as the game asks before it quits
        Item {
            visible: panel.page === "ask"
            y: panel.tile
            width: parent.width
            height: panel.rows * panel.tile
            Image { visible: ApStyle.tiled; x: ApStyle.px(16); y: said.y - ApStyle.px(8); width: ApStyle.px(45); height: width; source: ApStyle.tiled ? ApStyle.picture("info") : ""; mipmap: true }
            ApText {
                id: said
                anchors.verticalCenter: parent.verticalCenter
                x: ApStyle.px(77)
                width: parent.width - x - ApStyle.px(50)
                size: 23
                color: "#505050"
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                lineHeightMode: Text.FixedHeight
                lineHeight: ApStyle.px(29)
                text: panel.explained
            }
        }

        // Its snapshots, the newest first
        Item {
            visible: panel.page === "snapshots"
            y: panel.tile
            width: parent.width
            height: panel.rows * panel.tile
            ApText { x: ApStyle.px(14); y: ApStyle.px(8); width: parent.width - 2 * x; size: 19; color: ApInstances.failed !== "" ? ApStyle.orangeText : "#484848"
                text: ApInstances.failed !== "" ? "That did not work: " + ApInstances.failed + "." : panel.working1 ? panel.verbs[ApInstances.busy.what] + " …" : ApStyle.whole(panel.shown) + (snaps.count === 0 ? " has none yet." : " can go back to each of these.") }
            ListView {
                id: snaps
                y: ApStyle.px(36)
                width: parent.width
                height: parent.height - y - ApStyle.px(14)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: panel.it ? (panel.it.snapshots || []).slice().reverse() : []
                delegate: Item {
                    id: snap
                    required property var modelData
                    readonly property bool hot: over.hovered && !panel.working
                    width: snaps.width
                    height: ApStyle.px(35)
                    HoverHandler { id: over; onHoveredChanged: if (snap.hot) ApStage.sound("menu-focus") }
                    ApMenuRow { width: parent.width; text: panel.when(snap.modelData.at); value: snap.hot ? "" : snap.modelData.name; chosen: snap.hot }
                    Row {
                        visible: snap.hot
                        anchors { right: parent.right; rightMargin: ApStyle.px(14); verticalCenter: parent.verticalCenter }
                        spacing: ApStyle.px(10)
                        ApMenuButton { text: "Go back"; onClicked: panel.ask("restore", snap.modelData.name) }
                        ApMenuButton { text: "Delete"; onClicked: panel.ask("forget", snap.modelData.name) }
                    }
                }
            }
        }

        // Its journal
        Item {
            visible: panel.page === "log"
            x: ApStyle.px(14)
            y: panel.tile + ApStyle.px(10)
            width: parent.width - 2 * x
            height: panel.rows * panel.tile - ApStyle.px(24)
            ApText { visible: ApInstances.reading || ApInstances.logged === ""; color: "#484848"; text: ApInstances.reading ? "Reading …" : "Nothing to read." }
            Flickable {
                id: paper
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: lines.height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                // The date and the name of the machine are the same on every line: only the hour
                // and what follows is to be read
                Text {
                    id: lines
                    width: paper.width - ApStyle.px(10)
                    text: ApInstances.logged.split("\n").map(l => l.replace(/^\w+ +\d+ (\d\d:\d\d:\d\d) \S+ /, "$1  ")).join("\n")
                    font { family: ApStyle.mono; pixelSize: Math.max(9, ApStyle.px(13)) }
                    lineHeight: 1.2
                    color: "black"
                    wrapMode: Text.WrapAnywhere
                    textFormat: Text.PlainText
                    onTextChanged: Qt.callLater(() => paper.contentY = Math.max(0, height - paper.height))
                }
            }
        }
    }

    // ------------------------------------------------------------------ The buttons under it
    Row {
        y: flip.height + ApStyle.px(17)
        spacing: ApStyle.px(17)
        ApMenuButton { visible: panel.page === "ask"; text: { const e = panel.entries.find(o => o.id === panel.wanted); return e ? e.text : panel.wanted === "restore" ? "Go back" : "Delete" } onClicked: panel.confirm() }
        ApMenuButton { visible: panel.page === "ask"; text: "Cancel"; onClicked: panel.back() }
        ApMenuButton { visible: panel.page === "snapshots"; enabled: !panel.working && !!panel.it; text: "Take one now"; onClicked: { ApStage.sound("menu-accept"); ApInstances.act("snapshot", panel.shown) } }
        ApMenuButton { visible: panel.page === "log"; enabled: !ApInstances.reading; text: "Read again"; onClicked: { ApStage.sound("menu-accept"); ApInstances.log(panel.shown) } }
        ApMenuButton { visible: panel.page === "snapshots" || panel.page === "log"; text: "Back"; onClicked: panel.back() }
        ApMenuButton { visible: panel.page === "state"; text: "Close"; onClicked: panel.back() }
    }
}
