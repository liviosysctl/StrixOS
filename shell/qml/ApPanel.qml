// A container of the building as a slide of its own (ApSheet), after the slides of the investment
// films that show a small thing large: a click on its box, and the building steps aside, two lines
// open from the box to a circle, and in the circle the machine stands lifted apart, each part with
// its reading beside it. At the left, where the main menu of Portal 2 has its lines, is all that
// can be done to it (ApInstances, ApMenuLine): a line takes the place of the others when it asks
// something first or has more to show (its snapshots); its journal opens in a frame over the rest.
// The keys: up and down choose, Return does it, Escape goes one step back.
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import Quickshell

Item {
    id: panel

    required property var sheet
    /// The building (ApScene), which stands on this slide too, smaller
    required property var scene
    /// The machine it is open for, or nothing
    property string name: ""
    signal closed()
    /// Something opened that is a window of its own: the sheet makes way
    signal windowed()

    readonly property bool open: name !== ""
    /// 0 while the slide of the house is there, 1 while this one covers it
    property real value: open ? 1 : 0
    Behavior on value { NumberAnimation { duration: ApStyle.ms(panel.open ? 420 : 280); easing.type: panel.open ? Easing.OutCubic : Easing.InCubic } }
    visible: value > 0
    /// What it shows stays while it fades
    property string shown: ""
    onNameChanged: {
        ApInstances.watched = name
        if (name === "") return
        shown = name
        turn("menu")
        forceActiveFocus()
    }
    readonly property var it: ApInstances.find(shown)
    readonly property string status: it ? String(it.status) : ""
    readonly property bool runs: status === "Running"
    readonly property bool frozen: status === "Frozen"
    readonly property bool working: ApInstances.busy !== null
    /// What is being done to this one right now, or nothing
    readonly property string doing: ApInstances.busy !== null && ApInstances.busy.name === shown ? ApInstances.busy.what : ""

    // ------------------------------------------------------------------ What there is to do
    /// `asks` is the question before it, as what is said under "Restart DEG-GIT-01?"
    readonly property var commands: {
        const out = [], stops = "What runs in it is gone until it is back."
        // One that stands still is most likely opened to get it going again
        if (status === "Stopped") out.push({ id: "start", text: "Start" })
        if (frozen) out.push({ id: "resume", text: "Resume" })
        if (runs) out.push({ id: "shell", text: "Shell" }, { id: "log", text: "Log" })
        out.push({ id: "snapshots", text: "Snapshots" }, { id: "web", text: "Web interface" })
        if (runs) {
            out.push({ id: "restart", text: "Restart", asks: stops + " That takes a few seconds." })
            out.push({ id: "freeze", text: "Freeze", asks: "It stops where it is, keeps its memory and answers nobody until it is resumed." })
            out.push({ id: "stop", text: "Shut down", asks: "It shuts down in order and stays off until it is started again. What runs in it is gone until then." })
        }
        if (runs || frozen) out.push({ id: "kill", text: "Force off", asks: "The plug is pulled. What it has not written yet is lost. Only for a machine that no longer shuts down." })
        return out
    }
    readonly property var verbs: ({ start: "Starting", stop: "Shutting down", kill: "Pulling the plug", restart: "Restarting", freeze: "Freezing", resume: "Resuming", snapshot: "Taking a snapshot", restore: "Going back", forget: "Deleting the snapshot" })
    readonly property var snapshots: it ? (it.snapshots || []).slice().reverse() : []

    /// What the lines at the left are: menu, ask, snapshots, one (of them) or log
    property string page: "menu"
    /// What the question is about: the id of a command, or restore or forget with a snapshot
    property string wanted: ""
    property string snapshot: ""
    /// The lines as they stand now: { id, text, end, plain, off }
    readonly property var lines: {
        const back = { id: "back", text: "Back" }
        if (page === "ask") return [{ id: "yes", text: ({ restore: "Go back to it", forget: "Delete it" })[wanted] || (commands.find(c => c.id === wanted) || {}).text || "Yes" }, { id: "back", text: "Cancel" }]
        if (page === "log") return [{ id: "again", text: "Read again", off: ApInstances.reading }, back]
        if (page === "one") return [{ id: "restore", text: "Go back to it", off: working }, { id: "forget", text: "Delete it", off: working }, back]
        if (page === "snapshots") return [{ id: "take", text: "Take one now", off: working || !it }, back].concat(snapshots.map(s => ({ id: "snap:" + s.name, text: when(s.at), end: s.name, plain: true })))
        return commands.map(c => ({ id: c.id, text: c.text, off: working && ["shell", "log", "web", "snapshots"].indexOf(c.id) < 0, asks: c.asks }))
    }
    property int at: 0
    readonly property var entry: lines[at] || null
    onLinesChanged: if (at >= lines.length) at = Math.max(0, lines.length - 1)
    function step(by) { if (lines.length > 0) point((at + by + lines.length) % lines.length) }
    function point(n) {
        if (at === n) return
        at = n
        ApStage.sound("menu-focus")
    }
    /// Other lines, the first of them chosen; of a question the one that does nothing, so that a
    /// key pressed twice does not answer it
    function turn(to) { page = to; at = to === "ask" ? 1 : 0; fresh.restart() }
    NumberAnimation { id: fresh; target: list; property: "come"; from: 0; to: 1; duration: ApStyle.ms(200); easing.type: Easing.OutQuad }

    function choose(e) {
        if (!e || e.off) { ApStage.sound("menu-invalid"); return }
        if (e.id === "back") { back(); return }
        ApStage.sound("menu-accept")
        if (e.id === "shell") { ApInstances.shell(shown); panel.windowed() }
        else if (e.id === "web") { ApInstances.web(shown); panel.windowed() }
        else if (e.id === "log") { ApInstances.log(shown); turn("log") }
        else if (e.id === "again") ApInstances.log(shown)
        else if (e.id === "snapshots") turn("snapshots")
        else if (e.id === "take") ApInstances.act("snapshot", shown)
        else if (e.id.startsWith("snap:")) { snapshot = e.id.slice(5); turn("one") }
        else if (e.id === "restore" || e.id === "forget" || e.asks) ask(e.id)
        else if (e.id === "yes") {
            const what = wanted, snap = snapshot
            turn(what === "restore" || what === "forget" ? "snapshots" : "menu")
            ApInstances.act(what, shown, what === "restore" || what === "forget" ? snap : "")
        } else ApInstances.act(e.id, shown)
    }
    function ask(what, snap) { wanted = what; if (snap) snapshot = snap; turn("ask") }
    /// One step back: from other lines to the menu; false when there is none left
    function back() {
        if (!open) return false
        ApStage.sound("menu-back")
        if (page === "ask") turn(wanted === "restore" || wanted === "forget" ? "one" : "menu")
        else if (page === "one") turn("snapshots")
        else if (page !== "menu") turn("menu")
        else panel.closed()
        return true
    }
    Keys.onUpPressed: step(-1)
    Keys.onDownPressed: step(1)
    Keys.onReturnPressed: choose(entry)
    Keys.onEnterPressed: choose(entry)
    Keys.onEscapePressed: back()

    /// When the snapshot in question was taken
    readonly property string taken: { const s = it ? (it.snapshots || []).find(o => o.name === snapshot) : null; return s ? when(s.at) : snapshot }
    /// The first words over the lines, and the sentence after them
    readonly property string lead: {
        const word = { restart: "Restart ", stop: "Shut down ", kill: "Force off ", freeze: "Freeze " }[wanted]
        return page === "ask" ? (word ? word + shown + "?" : wanted === "restore" ? "Go back to " + taken + "?" : "Delete this snapshot?")
            : page === "one" ? taken : page === "snapshots" ? "Snapshots" : page === "log" ? "Log" : shown
    }
    readonly property string said: {
        if (page === "ask") return wanted === "restore" ? "The disk of " + shown + " is again as it was then. Everything written since is lost, and it restarts."
            : wanted === "forget" ? "The way back to " + taken + " is gone with it." : (commands.find(c => c.id === wanted) || {}).asks || ""
        if (page === "one") return "is when " + snapshot + " of " + shown + " was taken."
        if (page === "snapshots") return doing !== "" ? panel.verbs[doing] + " …" : snapshots.length === 0 ? "of " + shown + ": there is none yet." : "of " + shown + ". It can go back to each of them."
        if (page === "log") return "of " + shown + ", the last lines."
        return told
    }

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
        if (doing !== "") return panel.verbs[doing].toLowerCase() + " …"
        if (!it) return !ApInstances.asked ? "– asking its server …" : ApInstances.silent.length > 0 ? ApInstances.silent.join(" and ") + " does not answer." : "is on no server."
        const where = " on " + it.server + (it.addresses && it.addresses.length > 0 ? ", " + it.addresses[0] : "")
        return ({ Running: "runs", Stopped: "is off", Frozen: "is frozen" }[status] || "is " + status.toLowerCase()) + where + "."
    }

    // ------------------------------------------------------------------ The slide
    ApGround { anchors.fill: parent; opacity: panel.value }
    // A press beside everything leads back to the slide of the house
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onClicked: panel.closed(); onWheel: wheel => wheel.accepted = true }

    /// The room right of the lines, for the building, the circle and what is written beside it
    readonly property rect field: { const r = sheet.cells(3, 1, 9, 6); return Qt.rect(r.x + ApStyle.px(20), r.y - ApStyle.px(30), r.width - ApStyle.px(20), r.height) }
    readonly property real notes: Math.max(ApStyle.px(215), field.width * 0.215)
    readonly property real gap: ApStyle.px(34)
    /// The circle: how large, and where its middle is
    readonly property real wide: Math.min(field.height * 0.94, (field.width - notes - 2 * gap) * 0.56)
    readonly property point middle: Qt.point(field.x + field.width - notes - gap - wide / 2, field.y + field.height * 0.5)

    // The building steps aside: the picture of the one on the slide of the house, which goes on
    // living, smaller. A click on another of its machines takes that one
    ShaderEffectSource {
        id: house
        sourceItem: panel.scene
        live: panel.visible
        hideSource: panel.visible
        mipmap: true
        smooth: true
        readonly property real part: Math.min(1, (panel.field.width - panel.notes - 2 * panel.gap - panel.wide) / Math.max(1, panel.scene.width))
        readonly property real k: 1 + (part - 1) * panel.value
        width: panel.scene.width * k
        height: panel.scene.height * k
        x: panel.scene.x + (panel.field.x - panel.scene.x) * panel.value
        y: panel.scene.y + (panel.middle.y + panel.wide * 0.16 - panel.scene.height * part / 2 - panel.scene.y) * panel.value
        opacity: panel.page === "log" ? 1 - 0.85 * panel.value : 1
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(160) } }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            enabled: panel.page !== "log"
            property string over: ""
            cursorShape: over !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPositionChanged: mouse => { const n = panel.scene.hit(mouse.x / house.k, mouse.y / house.k); over = panel.scene.opens(n) ? n : "" }
            onClicked: if (over !== "" && over !== panel.name) { ApStage.sound("menu-accept"); panel.name = over } else if (over === "") panel.closed()
        }
    }

    // The circle, and the two lines that open to it from the machine
    Item {
        id: loupe
        anchors.fill: parent
        visible: opacity > 0.01
        opacity: panel.page === "log" ? 0 : Math.min(1, panel.value * 1.6)
        Behavior on opacity { enabled: panel.value === 1; NumberAnimation { duration: ApStyle.ms(160) } }
        /// How far it has opened
        readonly property real grown: Math.max(0, (panel.value - 0.25) / 0.75)
        readonly property var seat: panel.shown !== "" ? panel.scene.seatOf(panel.shown) : null
        readonly property point from: {
            if (!seat) return panel.middle
            const p = panel.scene.at(seat.u + 0.5, seat.v + 0.5, 0.5)
            return Qt.point(house.x + p.x * house.k, house.y + p.y * house.k)
        }
        readonly property real r: Math.max(1, panel.wide / 2 * grown)
        readonly property point mid: Qt.point(from.x + (panel.middle.x - from.x) * grown, from.y + (panel.middle.y - from.y) * grown)
        /// Where a line from the machine touches the circle, above (-1) or below it (1)
        function touch(side) {
            const dx = from.x - mid.x, dy = from.y - mid.y, d = Math.hypot(dx, dy)
            // The circle has not left the machine yet
            if (d <= r) return from
            const a = Math.atan2(dy, dx) + side * Math.acos(r / d) * (dx < 0 ? -1 : 1)
            return Qt.point(mid.x + r * Math.cos(a), mid.y + r * Math.sin(a))
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: ApStyle.leader
                strokeColor: ApStyle.rule
                fillColor: Qt.rgba(1, 1, 1, 0.3)
                PathAngleArc { centerX: loupe.mid.x; centerY: loupe.mid.y; radiusX: loupe.r; radiusY: loupe.r; startAngle: 0; sweepAngle: 360 }
            }
            component Fan: ShapePath {
                property int side: 1
                readonly property point end: loupe.touch(side)
                strokeWidth: ApStyle.leader
                strokeColor: ApStyle.rule
                fillColor: "transparent"
                startX: loupe.from.x
                startY: loupe.from.y
                PathLine { x: end.x; y: end.y }
            }
            Fan { side: -1 }
            Fan { side: 1 }
        }

        // The machine, lifted apart
        ApPropSlot {
            id: picture
            kind: "machine"
            fits: panel.visible
            height: panel.wide * 0.82
            width: height / seen.tall
            x: Math.round(panel.middle.x - width / 2)
            y: Math.round(panel.middle.y - height / 2)
            opacity: Math.max(0, (panel.value - 0.6) / 0.4)
        }
        ApPropView { id: seen; kind: "machine"; width: picture.width; height: picture.height }
        readonly property var shares: !panel.it || panel.status === "Stopped" ? [0, 0, 0]
            : [panel.it.share ? panel.it.share / 100 : 0, panel.it.memoryLimit ? panel.it.memory / panel.it.memoryLimit : 0, 0]
        Binding { target: picture.item; property: "shares"; value: loupe.shares; when: picture.ready }
        Binding { target: picture.item; property: "live"; value: panel.open && panel.runs; when: picture.ready }

        // What each part is at, beside the circle, level with it
        Reading {
            to: loupe.corner(0)
            lead: "Processor" + (!panel.runs || !panel.it || panel.it.share === null ? "" : " " + Math.round(panel.it.share) + " %")
            said: !panel.runs ? "is at rest." : panel.it.share === null ? "…" : "of a core, with " + panel.it.processes + " processes."
        }
        Reading {
            to: loupe.corner(1)
            lead: "Memory" + (panel.runs && panel.it.memoryLimit ? " " + Math.round(100 * loupe.shares[1]) + " %" : "")
            said: !panel.it || !panel.it.memory || panel.status === "Stopped" ? "is empty." : panel.size(panel.it.memory) + (panel.it.memoryLimit ? " of " + panel.size(panel.it.memoryLimit) + "." : ".")
        }
        Reading {
            to: loupe.corner(2)
            lead: "Disk"
            said: !panel.it ? "" : panel.size(panel.it.disk) + "."
        }
        Reading {
            readonly property string kept: panel.snapshots.length > 0 ? " Last snapshot on " + panel.when(panel.snapshots[0].at) + "." : " There is no snapshot of it."
            to: { const p = seen.project(Qt.vector3d(75, -20, -30)); return Qt.point(picture.x + p.x, picture.y + p.y) }
            lead: panel.runs ? "Running" : panel.status || "Unknown"
            said: panel.runs && panel.it.startedAt ? "for " + panel.since(panel.it.startedAt) + "." + (panel.it.autostart === "false" ? " It does not start by itself." : "") + kept : panel.it ? "on " + panel.it.server + "." + kept : ""
        }
        function corner(i) { const p = seen.corner(i, 1); return Qt.point(picture.x + p.x, picture.y + p.y) }
    }
    component Reading: Item {
        id: reading
        property point to
        property alias lead: words.lead
        property alias said: words.said
        visible: words.said !== ""
        opacity: picture.stands ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(240) } }
        ApNote { id: words; x: panel.middle.x + panel.wide / 2 + panel.gap; y: reading.to.y - ApStyle.px(17); width: panel.notes; leadSize: 28; size: 21 }
        ApWire { across: true; from: Qt.point(words.x - ApStyle.px(12), reading.to.y); to: reading.to }
    }

    // Its journal, in the thin frame the slides put a list in
    Rectangle {
        id: journal
        readonly property bool on: panel.page === "log"
        visible: opacity > 0.01
        opacity: on ? panel.value : 0
        Behavior on opacity { enabled: panel.value === 1; NumberAnimation { duration: ApStyle.ms(160) } }
        x: panel.field.x
        y: panel.field.y
        width: panel.field.width
        height: panel.field.height
        color: Qt.rgba(0.93, 0.935, 0.96, 0.8)
        border.width: ApStyle.leader
        border.color: ApStyle.rule
        MouseArea { anchors.fill: parent; onWheel: wheel => wheel.accepted = true }
        ApText { x: ApStyle.px(22); y: ApStyle.px(16); visible: ApInstances.reading || ApInstances.logged === ""; color: ApStyle.inkSoft; text: ApInstances.reading ? "Reading …" : "Nothing to read." }
        Flickable {
            id: paper
            anchors { fill: parent; margins: ApStyle.px(20) }
            clip: true
            contentWidth: width
            contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            // The date and the name of the machine are the same on every line: only the hour and
            // what follows is to be read
            Text {
                id: rows
                width: paper.width - ApStyle.px(12)
                text: ApInstances.logged.split("\n").map(l => l.replace(/^\w+ +\d+ (\d\d:\d\d:\d\d) \S+ /, "$1  ")).join("\n")
                font { family: ApStyle.mono; pixelSize: Math.max(9, ApStyle.px(15)) }
                lineHeight: 1.25
                color: ApStyle.ink
                wrapMode: Text.WrapAnywhere
                textFormat: Text.PlainText
                onTextChanged: Qt.callLater(() => paper.contentY = Math.max(0, height - paper.height))
            }
        }
    }

    // ------------------------------------------------------------------ The lines at the left
    ApMark { x: panel.sheet.grid.left + panel.sheet.inset; y: ApStyle.px(54); height: ApStyle.px(74); width: implicitWidth; opacity: panel.value }
    Item {
        id: side
        readonly property var home: panel.sheet.cells(0, 1, 3, 7)
        x: home.x
        y: ApStyle.px(190)
        width: home.width
        height: panel.height - y - ApStyle.px(90)
        opacity: Math.max(0, (panel.value - 0.3) / 0.7)
        ApNote {
            id: head
            x: panel.sheet.inset
            width: parent.width - 2 * x
            leadSize: 34
            size: 21
            lead: panel.lead
            said: panel.said
            alarm: ApInstances.failed !== "" && panel.page !== "ask" ? "That did not work: " + ApInstances.failed + "." : ""
            alarmTone: ApStyle.orangeText
        }
        Rectangle { x: panel.sheet.inset; y: head.height + ApStyle.px(8); width: parent.width - 2 * x; height: ApStyle.leader; antialiasing: true; color: ApStyle.rule }
        ListView {
            id: list
            property real come: 1
            y: head.height + ApStyle.px(26)
            width: parent.width
            height: parent.height - y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: panel.lines
            opacity: come
            transform: Translate { x: (list.come - 1) * ApStyle.px(24) }
            delegate: ApMenuLine {
                id: one
                required property var modelData
                required property int index
                width: list.width
                text: modelData.text + (panel.doing === modelData.id ? " …" : "")
                end: modelData.end || ""
                plain: modelData.plain === true
                able: !modelData.off
                chosen: panel.at === index
                onPointed: panel.point(index)
                onPressed: panel.choose(modelData)
            }
        }
    }
    ApTitleBlock {
        readonly property var home: panel.sheet.cells(7, 7, 5, 1)
        x: home.x
        width: home.width
        y: panel.sheet.titleFoot - height
        opacity: Math.max(0, (panel.value - 0.5) / 0.5)
        title: "Container Maintenance Programme"
        legal: "One machine of the house, taken apart. Whoever pulls a plug does so on their own account."
        name: panel.shown
    }
}
