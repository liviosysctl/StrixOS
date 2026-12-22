// The panel of a machine of the building (ApSheet): a click on its box opens it beside the box,
// as the puzzle maker of Portal 2 opens the menu of an item. All that is done to a container of
// Incus is done here (ApInstances): at the left what there is to do, at the right what belongs
// to the line that is chosen: how the machine is, a question before anything that interrupts it,
// its snapshots, the last lines of its journal.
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
        page = "state"
        wanted = ""
        moved = false
        at = Math.max(0, first())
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
            out.push({ id: "stop", text: "Shut down", asks: "It shuts down in order and stays off until it is started again. " + stops })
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
            if (!entries[n].line && !entries[n].off) { at = n; moved = true; ApStage.sound("tick"); return }
        }
    }
    onEntriesChanged: if (!moved || !entries[at] || entries[at].line || entries[at].off) at = Math.max(0, first())

    function choose(e) {
        if (!able(e)) return
        ApStage.sound("press")
        if (e.id === "shell") { ApInstances.shell(shown); panel.windowed() }
        else if (e.id === "web") { ApInstances.web(shown); panel.windowed() }
        else if (e.id === "log") { page = "log"; ApInstances.log(shown) }
        else if (e.id === "snapshots") page = "snapshots"
        else if (e.asks) ask(e.id, "")
        else { page = "state"; ApInstances.act(e.id, shown) }
    }
    function ask(what, snap) { wanted = what; snapshot = snap; page = "ask" }
    function confirm() {
        if (page !== "ask" || working) return
        ApStage.sound("press")
        const what = wanted, snap = snapshot
        page = what === "restore" || what === "forget" ? "snapshots" : "state"
        ApInstances.act(what, shown, snap)
    }
    /// One step back: from a page to how the machine is; false when there is none left
    function back() {
        if (!open) return false
        if (page === "ask" && (wanted === "restore" || wanted === "forget")) page = "snapshots"
        else if (page !== "state") page = "state"
        else panel.closed()
        return true
    }
    Keys.onUpPressed: step(-1)
    Keys.onDownPressed: step(1)
    Keys.onReturnPressed: page === "ask" ? confirm() : choose(entry)
    Keys.onEnterPressed: page === "ask" ? confirm() : choose(entry)
    Keys.onEscapePressed: back()

    /// What the question says
    readonly property string question: ({ restart: "Restart ", stop: "Shut down ", kill: "Force off ", freeze: "Freeze " }[wanted] || "") !== ""
        ? { restart: "Restart ", stop: "Shut down ", kill: "Force off ", freeze: "Freeze " }[wanted] + shown + "?"
        : wanted === "restore" ? "Go back to " + snapshot + "?" : wanted === "forget" ? "Delete " + snapshot + "?" : ""
    readonly property string explained: wanted === "restore" ? "Its disk is again as it was then. Everything written since is lost, and it restarts."
        : wanted === "forget" ? "There is no way back to it after that." : (entries.find(e => e.id === wanted) || {}).asks || ""

    // ------------------------------------------------------------------ In words
    function size(bytes) {
        if (bytes === null || bytes === undefined) return "unknown"
        const g = bytes / 1073741824
        return g >= 10 ? Math.round(g) + " GiB" : g >= 1 ? g.toFixed(1) + " GiB" : Math.round(bytes / 1048576) + " MiB"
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
    width: ApStyle.px(560)
    height: ApStyle.px(430)
    x: toRight ? beside.x + beside.width + gap : Math.max(room.x, beside.x - gap - width)
    y: Math.max(room.y, Math.min(room.y + room.height - height, beside.y + beside.height / 2 - height * 0.35))
    visible: opacity > 0.01
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.97
    transformOrigin: toRight ? Item.Left : Item.Right
    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }

    ApMenuPlate { anchors.fill: parent }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }

    // ------------------------------------------------------------------ Its head
    Item {
        id: head
        x: ApStyle.px(24)
        y: ApStyle.px(18)
        width: parent.width - 2 * x
        height: ApStyle.px(58)
        ApText { id: title; kind: "lead"; color: ApStyle.cardInk; text: ApStyle.whole(panel.shown) }
        ApText {
            anchors { top: title.bottom; topMargin: ApStyle.px(1) }
            width: parent.width
            size: 18
            color: panel.status === "" || panel.runs || panel.working1 ? ApStyle.inkSoft : ApStyle.orangeText
            text: panel.told
        }
        ApButton { anchors { right: parent.right; top: parent.top } ink: ApStyle.cardInk; size: 17; text: "Close"; onClicked: panel.closed() }
    }

    // ------------------------------------------------------------------ What there is to do
    Column {
        id: menu
        x: ApStyle.px(12)
        y: head.y + head.height + ApStyle.px(12)
        width: ApStyle.px(184)
        Repeater {
            model: panel.entries
            ApMenuItem {
                required property var modelData
                required property int index
                width: menu.width
                line: modelData.line === true
                text: modelData.text || ""
                chosen: panel.at === index
                open: panel.page === modelData.id || panel.page === "ask" && panel.wanted === modelData.id
                able: panel.able(modelData)
                busy: panel.working1 && ApInstances.busy.what === modelData.id
                onPointed: { panel.at = index; panel.moved = true }
                onPressed: panel.choose(modelData)
            }
        }
    }
    Rectangle { x: menu.x + menu.width + ApStyle.px(12); y: menu.y; width: ApStyle.line; height: panel.height - y - ApStyle.px(20); color: ApStyle.hair }

    // ------------------------------------------------------------------ What belongs to it
    Item {
        id: side
        x: menu.x + menu.width + ApStyle.px(34)
        y: menu.y + ApStyle.px(4)
        width: panel.width - x - ApStyle.px(24)
        height: panel.height - y - ApStyle.px(20)

        // How it is
        Column {
            visible: panel.page === "state"
            width: parent.width
            spacing: ApStyle.px(12)
            ApMeter { width: parent.width; text: "Processor"; value: !panel.it || !panel.runs ? "" : panel.it.share === null ? "…" : Math.round(panel.it.share) + " % of a core"; share: panel.it && panel.it.share ? panel.it.share / 100 : 0 }
            ApMeter { width: parent.width; text: "Memory"; value: panel.it && panel.it.memory && panel.status !== "Stopped" ? panel.size(panel.it.memory) + (panel.it.memoryLimit ? " of " + panel.size(panel.it.memoryLimit) : "") : ""; share: panel.it && panel.it.memoryLimit && panel.status !== "Stopped" ? panel.it.memory / panel.it.memoryLimit : 0 }
            Fact { text: "Disk"; value: panel.it ? panel.size(panel.it.disk) : "" }
            Fact { text: "Processes"; value: panel.it && panel.runs ? String(panel.it.processes) : "" }
            Fact { text: "Last snapshot"; value: { const s = panel.it ? panel.it.snapshots || [] : []; return s.length > 0 ? panel.when(s[s.length - 1].at) : panel.it ? "none" : "" } }
            Fact { text: "Starts with its server"; value: !panel.it ? "" : panel.it.autostart === "false" ? "no" : "yes" }
            ApText {
                width: parent.width
                visible: text !== ""
                size: 18
                wrapMode: Text.Wrap
                maximumLineCount: 3
                color: ApInstances.failed !== "" ? ApStyle.orangeText : ApStyle.inkSoft
                text: ApInstances.failed !== "" ? "That did not work: " + ApInstances.failed + "." : panel.entry && panel.entry.hint ? panel.entry.hint + "." : ""
            }
        }

        // The question before it
        Column {
            visible: panel.page === "ask"
            width: parent.width
            spacing: ApStyle.px(12)
            ApText { width: parent.width; kind: "lead"; size: 25; color: ApStyle.cardInk; wrapMode: Text.Wrap; maximumLineCount: 2; text: panel.question }
            ApText { width: parent.width; color: ApStyle.cardInk; wrapMode: Text.Wrap; maximumLineCount: 6; lineHeightMode: Text.FixedHeight; lineHeight: ApStyle.px(26); text: panel.explained }
            Item { width: 1; height: ApStyle.px(4) }
            Row {
                spacing: ApStyle.px(12)
                ApMenuButton { main: true; text: { const e = panel.entries.find(o => o.id === panel.wanted); return e ? e.text : panel.wanted === "restore" ? "Go back" : "Delete" } onClicked: panel.confirm() }
                ApMenuButton { text: "Cancel"; onClicked: panel.back() }
            }
        }

        // Its snapshots, the newest first
        Item {
            visible: panel.page === "snapshots"
            anchors.fill: parent
            ApMenuButton { id: take; enabled: !panel.working && !!panel.it; text: panel.working1 && ApInstances.busy.what === "snapshot" ? "Taking it …" : "Take one now"; onClicked: ApInstances.act("snapshot", panel.shown) }
            ApText { anchors { left: take.right; leftMargin: ApStyle.px(14); right: parent.right; verticalCenter: take.verticalCenter } size: 17; color: ApInstances.failed !== "" ? ApStyle.orangeText : ApStyle.inkSoft; text: ApInstances.failed }
            ListView {
                anchors { left: parent.left; right: parent.right; top: take.bottom; topMargin: ApStyle.px(12); bottom: parent.bottom }
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: panel.it ? (panel.it.snapshots || []).slice().reverse() : []
                delegate: Item {
                    id: snap
                    required property var modelData
                    width: ListView.view.width
                    height: ApStyle.px(38)
                    HoverHandler { id: over }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: ApStyle.line; color: ApStyle.hair }
                    ApText { id: day; anchors.verticalCenter: parent.verticalCenter; width: ApStyle.px(170); size: 19; color: ApStyle.cardInk; text: panel.when(snap.modelData.at) }
                    ApText { visible: !over.hovered; anchors { left: day.right; right: parent.right; verticalCenter: parent.verticalCenter } horizontalAlignment: Text.AlignRight; size: 17; color: ApStyle.inkSoft; text: snap.modelData.name }
                    Row {
                        visible: over.hovered && !panel.working
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: ApStyle.px(16)
                        ApButton { ink: ApStyle.cardInk; size: 18; text: "Go back"; onClicked: panel.ask("restore", snap.modelData.name) }
                        ApButton { ink: ApStyle.cardInk; size: 18; text: "Delete"; onClicked: panel.ask("forget", snap.modelData.name) }
                    }
                }
            }
        }

        // Its journal
        Item {
            visible: panel.page === "log"
            anchors.fill: parent
            ApText { visible: ApInstances.reading || ApInstances.logged === ""; color: ApStyle.inkSoft; text: ApInstances.reading ? "Reading …" : "Nothing to read." }
            Flickable {
                id: paper
                anchors.fill: parent
                clip: true
                contentWidth: lines.width
                contentHeight: lines.height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                // The date and the name of the machine are the same on every line: only the hour
                // and what follows is to be read
                Text {
                    id: lines
                    width: paper.width
                    text: ApInstances.logged.split("\n").map(l => l.replace(/^\w+ +\d+ (\d\d:\d\d:\d\d) \S+ /, "$1  ")).join("\n")
                    font { family: ApStyle.mono; pixelSize: Math.max(9, ApStyle.px(13)) }
                    lineHeight: 1.2
                    color: ApStyle.cardInk
                    wrapMode: Text.WrapAnywhere
                    textFormat: Text.PlainText
                    onTextChanged: Qt.callLater(() => paper.contentY = Math.max(0, height - paper.height))
                }
            }
        }
    }
    component Fact: Item {
        property string text
        property string value
        width: side.width
        height: ApStyle.px(24)
        ApText { anchors.verticalCenter: parent.verticalCenter; color: ApStyle.inkSoft; size: 19; text: parent.text }
        ApText { anchors { right: parent.right; verticalCenter: parent.verticalCenter } color: ApStyle.cardInk; size: 19; font.weight: Font.Bold; text: parent.value }
    }
}
