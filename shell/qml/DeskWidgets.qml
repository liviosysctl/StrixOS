// The widgets of the desktop on their grid (WidgetGrid in StrixUI), over the plate. Each covers
// whole cells, stands anywhere and is drawn for what it shows: the system as the line of its load,
// what plays as its cover, the day as a calendar page, the battery as a battery, the timer as a
// dial, the disk as a store that fills, the network as its waves and its traffic. Each lays itself
// out anew for the shape it is pulled to (small, wide, tall, large; Widget.shape).
// Pulling an edge or a corner sizes a widget, a drag where nothing in it takes the press moves it,
// at any time. Arranging puts widgets on and takes them off: a right click on the desktop starts
// it, as do Super Shift W, "Arrange widgets" in the search, Settings › Themes and
// `widgets arrange` (ipc); Done on the shelf, or the same again, ends it.
// The layout is ~/.config/strix/widgets.json, watched, so a change by hand or by the assistant
// shows at once:
//   [{ "id": "system", "type": "system", "col": 0, "row": 0, "w": 4, "h": 2 }]
// An entry may bring a `source`, a QML file whose root is a Widget, and `props` for it: that is
// how a widget from outside comes onto the desktop. Until the file exists the desktop shows the
// system and what is playing, at its left edge.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import Strix

Item {
    id: root

    property bool arranging: false
    property var layout: []
    /// The plate on the desktop and the item it fills: the widgets stand on it frosted
    property url backdrop
    property Item backdropArea: null

    // The timer runs here, not in its widget, so it goes on while the widget is off the desktop
    property int timerTotal: 25 * 60
    property int timerLeft: timerTotal
    property bool timerRunning: false
    /// A running job for the lens of the desktop: its share from 0 to 1 (below 0: none), who, what
    readonly property real job: timerRunning || timerLeft < timerTotal ? 1 - timerLeft / timerTotal : -1
    readonly property string jobTitle: "Timer"
    readonly property string jobText: root.clock(timerLeft) + (timerRunning ? " left" : " left, paused")
    function clock(seconds) { return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0") }
    /// Sets the timer to `seconds` while it stands, a minute at least
    function setTimer(seconds) {
        if (root.timerRunning) return
        root.timerTotal = Math.max(60, Math.round(seconds / 60) * 60)
        root.timerLeft = root.timerTotal
    }
    function resetTimer() { root.timerRunning = false; root.timerLeft = root.timerTotal }
    Timer {
        interval: 1000
        repeat: true
        running: root.timerRunning
        onTriggered: {
            root.timerLeft -= 1
            if (root.timerLeft > 0) return
            root.timerRunning = false
            root.timerLeft = root.timerTotal
            Quickshell.execDetached(["notify-send", "--app-name=Timer", "The timer is over", root.clock(root.timerTotal) + " have passed"])
        }
    }

    /// An amount of bytes as its number and its unit
    function amount(bytes) {
        return bytes >= 1e12 ? [(bytes / 1e12).toFixed(1), "TB"] : bytes >= 1e9 ? [String(Math.round(bytes / 1e9)), "GB"] : [String(Math.round(bytes / 1e6)), "MB"]
    }
    /// Bytes a second, in words
    function rate(bytes) {
        return bytes >= 1e9 ? (bytes / 1e9).toFixed(1) + " GB/s" : bytes >= 1e6 ? (bytes / 1e6).toFixed(1) + " MB/s" : Math.round(bytes / 1e3) + " KB/s"
    }
    /// A time span in words
    function span(seconds) {
        const h = Math.floor(seconds / 3600), m = Math.round((seconds % 3600) / 60)
        return h > 0 ? h + " h " + m + " min" : m + " min"
    }
    /// Adds a value to a history of the last `keep`
    function sample(list, value, keep) { return list.concat([value]).slice(-(keep || 60)) }

    // A right click on the desktop, or on a widget, starts and ends the arranging
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: root.arranging = !root.arranging
    }
    /// What the file held when it was last read or written: its own echo changes nothing
    property string written: ""

    IpcHandler {
        target: "widgets"
        function arrange(): void { root.arranging = !root.arranging }
        function isArranging(): bool { return root.arranging }
        function count(): int { return root.layout.length }
        /// start, pause or reset the timer
        function timer(what: string): void {
            if (what === "start") root.timerRunning = true
            else if (what === "pause") root.timerRunning = false
            else if (what === "reset") root.resetTimer()
        }
    }

    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/widgets.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoadFailed: root.layout = [{ id: "system", type: "system", col: 0, row: 0, w: 4, h: 2 }, { id: "playing", type: "playing", col: 0, row: 2, w: 4, h: 2 }]
        onLoaded: {
            if (text() === root.written) return
            root.written = text()
            let read = []
            try { read = JSON.parse(text()) } catch (e) {}
            root.layout = Array.isArray(read) ? read : []
        }
    }

    // A figure as the widgets show it: what it is, small, over the value in the serif with its unit.
    // `key` puts a short line before the words, the colour of its line in a graph
    component Reading: Column {
        id: reading
        property string caption
        property string value
        property string unit
        /// A word more, at the right of the caption
        property string detail
        property color key: "transparent"
        Item {
            width: reading.width
            height: name.height
            Rectangle { id: line; visible: reading.key.a > 0; width: visible ? 12 : 0; height: 2; radius: 1; color: reading.key; anchors.verticalCenter: parent.verticalCenter }
            Label { id: name; x: line.width + (line.visible ? Theme.space2 : 0); text: reading.caption; textStyle: "caption"; color: Theme.textMuted }
            Label {
                anchors.right: parent.right
                width: Math.min(implicitWidth, reading.width - name.x - name.width - Theme.space2)
                horizontalAlignment: Text.AlignRight
                text: reading.detail
                textStyle: "caption"
                color: Theme.textMuted
                elide: Text.ElideRight
            }
        }
        Row {
            spacing: Theme.space1
            Label { id: big; text: reading.value; textStyle: "emblem"; color: Theme.text }
            Label { text: reading.unit; textStyle: "caption"; color: Theme.textMuted; anchors.baseline: big.baseline }
        }
    }

    // Processor and memory, as the line of their load over the last two minutes
    Component {
        id: system
        Widget {
            id: widget
            property real load: 0
            property real memory: 0
            property real memUsed: 0
            property real memTotal: 0
            property int cores: 1
            property var loads: []
            property var memories: []
            property var last: null
            /// The programs that take the most of the processor, while there is room to show them
            property var busiest: []
            readonly property bool roomy: shape === "tall" || shape === "large"
            readonly property string amounts: (widget.memUsed / 1e9).toFixed(1) + " of " + Math.round(widget.memTotal / 1e9) + " GB"
            function share(v) { return String(Math.round(100 * v)) }
            /// top cuts names at 15 letters, and NixOS starts many programs through a wrapper named
            /// .name-wrapped: the name as one knows it
            function plain(name) { return name.startsWith(".") ? name.slice(1).replace(/-w(r(a(p(p(e(d)?)?)?)?)?)?$/, "") : name }

            FileView { id: stat; path: "/proc/stat"; printErrors: false }
            FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false }
            Timer {
                interval: 2000
                running: true
                repeat: true
                triggeredOnStart: true
                onTriggered: {
                    stat.reload()
                    meminfo.reload()
                    const lines = stat.text().split("\n")
                    const cpu = (lines[0] || "").trim().split(/\s+/).slice(1).map(Number)
                    widget.cores = Math.max(1, lines.filter(l => /^cpu\d/.test(l)).length)
                    if (cpu.length >= 5) {
                        const idle = cpu[3] + cpu[4], total = cpu.reduce((a, b) => a + b, 0)
                        if (widget.last && total > widget.last.total) {
                            widget.load = Math.max(0, 1 - (idle - widget.last.idle) / (total - widget.last.total))
                            widget.loads = root.sample(widget.loads, widget.load)
                        }
                        widget.last = { idle: idle, total: total }
                    }
                    const mem = {}
                    for (const line of meminfo.text().split("\n")) {
                        const m = line.match(/^(\w+):\s+(\d+)/)
                        if (m) mem[m[1]] = Number(m[2]) * 1024
                    }
                    if (mem.MemTotal) {
                        widget.memTotal = mem.MemTotal
                        widget.memUsed = mem.MemTotal - (mem.MemAvailable || 0)
                        widget.memory = widget.memUsed / mem.MemTotal
                        widget.memories = root.sample(widget.memories, widget.memory)
                    }
                }
            }
            // top, twice a second apart: its second look counts what each program took in between
            Process {
                id: top
                command: ["env", "LC_ALL=C", "top", "-b", "-n", "2", "-d", "1", "-w", "512", "-o", "%CPU"]
                stdout: StdioCollector {
                    onStreamFinished: {
                        const lines = text.split("\n")
                        let head = -1
                        lines.forEach((l, i) => { if (/^\s*PID\s+USER/.test(l)) head = i })
                        if (head < 0) return
                        const sum = {}
                        for (const l of lines.slice(head + 1)) {
                            const f = l.trim().split(/\s+/)
                            if (f.length < 12) continue
                            const name = widget.plain(f.slice(11).join(" ")), cpu = Number(f[8])
                            if (cpu > 0 && name !== "top") sum[name] = (sum[name] || 0) + cpu
                        }
                        widget.busiest = Object.keys(sum).map(n => ({ name: n, share: sum[n] / widget.cores / 100 }))
                            .sort((a, b) => b.share - a.share).slice(0, 4)
                    }
                }
            }
            Timer { interval: 5000; running: widget.roomy; repeat: true; triggeredOnStart: true; onTriggered: if (!top.running) top.running = true }

            Loader {
                anchors.fill: parent
                sourceComponent: widget.shape === "small" ? small : widget.shape === "wide" ? wide : stacked
            }
            Component {
                id: small
                Item {
                    Reading { width: parent.width; caption: "Processor"; value: widget.share(widget.load); unit: "%"; detail: "Memory " + widget.share(widget.memory) + " %" }
                    Trace { anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 72; values: widget.loads }
                }
            }
            Component {
                id: wide
                Row {
                    spacing: Theme.space5
                    readonly property real half: (width - spacing) / 2
                    Item {
                        width: parent.half
                        height: parent.height
                        Reading { width: parent.width; caption: "Processor"; value: widget.share(widget.load); unit: "%" }
                        Trace { anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 72; values: widget.loads }
                    }
                    Item {
                        width: parent.half
                        height: parent.height
                        Reading { width: parent.width; caption: "Memory"; value: widget.share(widget.memory); unit: "%"; detail: widget.amounts }
                        Trace { anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 72; values: widget.memories; color: Theme.textMuted }
                    }
                }
            }
            // Tall and large: both lines in one graph on one scale, and the programs that take the most
            Component {
                id: stacked
                Item {
                    Grid {
                        id: figures
                        width: parent.width
                        columns: widget.shape === "large" ? 2 : 1
                        columnSpacing: Theme.space5
                        rowSpacing: Theme.space2
                        Reading { width: (figures.width - (figures.columns - 1) * figures.columnSpacing) / figures.columns; caption: "Processor"; value: widget.share(widget.load); unit: "%"; key: Theme.text }
                        Reading { width: (figures.width - (figures.columns - 1) * figures.columnSpacing) / figures.columns; caption: "Memory"; detail: widget.amounts; value: widget.share(widget.memory); unit: "%"; key: Theme.textMuted }
                    }
                    Item {
                        id: graph
                        y: figures.height + Theme.space3
                        width: parent.width
                        height: parent.height - y - list.height - Theme.space3
                        Trace { anchors.fill: parent; values: widget.memories; color: Theme.textMuted; hatched: false; marker: false }
                        Trace { anchors.fill: parent; values: widget.loads }
                    }
                    Column {
                        id: list
                        anchors.bottom: parent.bottom
                        width: parent.width
                        visible: widget.busiest.length > 0
                        Label { text: "Taking the most"; textStyle: "caption"; color: Theme.textMuted; bottomPadding: Theme.space1 }
                        Repeater {
                            model: widget.busiest.slice(0, widget.shape === "large" || widget.rows > 4 ? 4 : 3)
                            Item {
                                required property var modelData
                                width: list.width
                                height: 20
                                Label { width: parent.width - share.width - Theme.space2; text: modelData.name; elide: Text.ElideRight; textStyle: "body" }
                                Label { id: share; anchors.right: parent.right; text: Math.max(1, Math.round(100 * modelData.share)) + " %"; textStyle: "value"; color: Theme.textMuted }
                            }
                        }
                    }
                }
            }
        }
    }

    // What is playing: its cover, the track, where it stands (a press or a drag on the line seeks) and the buttons
    Component {
        id: playing
        Widget {
            id: widget
            readonly property var player: {
                const players = Mpris.players.values
                return players.find(p => p.isPlaying) || players[0] || null
            }
            readonly property string track: player ? player.trackTitle || player.identity : "Nothing is playing"
            readonly property string artist: player ? player.trackArtist : ""
            readonly property string art: player ? player.trackArtUrl : ""
            readonly property real length: player && player.lengthSupported ? player.length : 0
            readonly property real position: player && player.positionSupported ? player.position : 0
            function time(s) { return root.clock(Math.max(0, Math.floor(s))) }
            padding: shape === "small" ? 0 : Theme.space2
            // MPRIS tells no position as it runs: ask again each second while it plays
            Timer { interval: 1000; repeat: true; running: !!widget.player && widget.player.isPlaying; onTriggered: widget.player.positionChanged() }

            component Scrub: Item {
                id: scrub
                height: 16
                readonly property real share: widget.length > 0 ? Math.min(1, widget.position / widget.length) : 0
                readonly property bool seekable: !!widget.player && widget.player.canSeek && widget.length > 0
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: Theme.alpha(Theme.text, 0.22) }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * scrub.share; height: Theme.lineBold; radius: 1; color: Theme.text }
                Rectangle {
                    visible: widget.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.width * scrub.share - width / 2
                    width: over.hovered || seek.active ? 10 : 6
                    height: width
                    radius: width / 2
                    color: Theme.text
                    Behavior on width { NumberAnimation { duration: Theme.durFast } }
                }
                HoverHandler { id: over; cursorShape: scrub.seekable ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: scrub.seekable; onTapped: (point) => widget.player.position = Math.max(0, Math.min(1, point.position.x / scrub.width)) * widget.length }
                DragHandler {
                    id: seek
                    target: null
                    enabled: scrub.seekable
                    onCentroidChanged: if (active) widget.player.position = Math.max(0, Math.min(1, centroid.position.x / scrub.width)) * widget.length
                }
            }
            component Controls: Row {
                visible: !!widget.player
                spacing: Theme.space1
                IconButton { iconName: "skip-back"; enabled: !!widget.player && widget.player.canGoPrevious; onClicked: widget.player.previous() }
                IconButton { iconName: widget.player && widget.player.isPlaying ? "pause" : "play"; enabled: !!widget.player && widget.player.canTogglePlaying; onClicked: widget.player.togglePlaying() }
                IconButton { iconName: "skip-forward"; enabled: !!widget.player && widget.player.canGoNext; onClicked: widget.player.next() }
            }

            Loader {
                anchors.fill: parent
                sourceComponent: widget.shape === "small" ? small : widget.shape === "wide" ? wide : stacked
            }
            // Small: the cover is the widget, the track over its foot
            Component {
                id: small
                Item {
                    Cover { anchors.fill: parent; source: widget.art; radius: widget.radius }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: parent.height * 0.62
                        radius: widget.radius
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.alpha(Theme.background, 0) }
                            GradientStop { position: 1; color: Theme.alpha(Theme.background, 0.86) }
                        }
                    }
                    Column {
                        x: Theme.space3
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.space3
                        width: parent.width - 2 * Theme.space3 - (play.visible ? play.width + Theme.space1 : 0)
                        Label { width: parent.width; text: widget.track; textStyle: "label"; elide: Text.ElideRight; color: Theme.text }
                        Label { width: parent.width; visible: text !== ""; text: widget.artist; textStyle: "caption"; elide: Text.ElideRight; color: Theme.textMuted }
                    }
                    IconButton {
                        id: play
                        visible: !!widget.player
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.space2
                        iconName: widget.player && widget.player.isPlaying ? "pause" : "play"
                        enabled: !!widget.player && widget.player.canTogglePlaying
                        onClicked: widget.player.togglePlaying()
                    }
                }
            }
            // Wide: the cover at the left, as high as the widget; the track, the line and the buttons beside it
            Component {
                id: wide
                Item {
                    Cover { id: cover; width: parent.height; height: parent.height; source: widget.art; radius: widget.radius - widget.padding }
                    Item {
                        x: cover.width + Theme.space4
                        y: Theme.space2
                        width: parent.width - x - Theme.space2
                        height: parent.height - 2 * Theme.space2
                        Column {
                            width: parent.width
                            Label { width: parent.width; text: widget.track; textStyle: "subtitle"; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; color: widget.player ? Theme.text : Theme.textMuted }
                            Label { width: parent.width; visible: text !== ""; text: widget.artist; textStyle: "caption"; elide: Text.ElideRight; color: Theme.textMuted }
                        }
                        Column {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            visible: !!widget.player
                            Scrub { width: parent.width }
                            Item {
                                width: parent.width
                                height: Theme.control
                                Controls { x: -Theme.space2 }
                                Label {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: widget.length > 0
                                    text: widget.time(widget.position) + " of " + widget.time(widget.length)
                                    textStyle: "caption"
                                    color: Theme.textMuted
                                }
                            }
                        }
                    }
                }
            }
            // Tall and large: the cover on top, as large as there is room for, the rest under it
            Component {
                id: stacked
                Item {
                    Cover {
                        id: cover
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width, parent.height - foot.height - Theme.space3)
                        height: width
                        source: widget.art
                        radius: widget.radius - widget.padding
                    }
                    Column {
                        id: foot
                        x: Theme.space2
                        anchors.bottom: parent.bottom
                        width: parent.width - 2 * Theme.space2
                        Label { width: parent.width; text: widget.track; textStyle: "subtitle"; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; color: widget.player ? Theme.text : Theme.textMuted }
                        Label { width: parent.width; visible: text !== ""; text: widget.artist; textStyle: "caption"; elide: Text.ElideRight; color: Theme.textMuted }
                        Scrub { width: parent.width; visible: !!widget.player }
                        Item {
                            width: parent.width
                            height: Theme.control
                            Controls { x: -Theme.space2 }
                            Label {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: widget.length > 0
                                text: widget.time(widget.position) + " of " + widget.time(widget.length)
                                textStyle: "caption"
                                color: Theme.textMuted
                            }
                        }
                    }
                }
            }
        }
    }

    // The day: a calendar page; wide with its week beside it, tall with the week under it, large the month
    Component {
        id: calendar
        Widget {
            id: widget
            property date now: new Date()
            Timer { interval: 60000; running: true; repeat: true; onTriggered: widget.now = new Date() }
            readonly property var weekdays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
            readonly property var months: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
            /// The seven days of this week, Monday first
            readonly property var week: {
                const d = new Date(now.getFullYear(), now.getMonth(), now.getDate())
                const monday = new Date(d.getFullYear(), d.getMonth(), d.getDate() - (d.getDay() + 6) % 7)
                return [0, 1, 2, 3, 4, 5, 6].map(i => new Date(monday.getFullYear(), monday.getMonth(), monday.getDate() + i))
            }
            /// The week of the year (ISO 8601)
            readonly property int weekNumber: {
                const d = new Date(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()))
                d.setUTCDate(d.getUTCDate() + 4 - (d.getUTCDay() || 7))
                return Math.ceil(((d - new Date(Date.UTC(d.getUTCFullYear(), 0, 1))) / 86400000 + 1) / 7)
            }
            function isToday(d) { return d.getDate() === now.getDate() && d.getMonth() === now.getMonth() && d.getFullYear() === now.getFullYear() }

            // The page: the weekday in the accent, the day large, the month under it
            component Page: Item {
                property real figure: 76
                Label { anchors.horizontalCenter: parent.horizontalCenter; text: widget.weekdays[widget.now.getDay()]; textStyle: "label"; color: Theme.accentText }
                Label {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 2
                    text: widget.now.getDate()
                    font.family: Theme.serif
                    font.pixelSize: parent.figure
                    font.italic: false
                    color: Theme.text
                }
                Label { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; text: widget.months[widget.now.getMonth()] + " " + widget.now.getFullYear(); textStyle: "caption"; color: Theme.textMuted }
            }

            Loader {
                anchors.fill: parent
                sourceComponent: widget.shape === "small" ? small : widget.shape === "wide" ? wide : widget.shape === "tall" ? tall : large
            }
            Component { id: small; Page {} }
            Component {
                id: wide
                Item {
                    Page { id: page; width: Math.min(136, parent.width * 0.42); height: parent.height }
                    Rectangle { x: page.width + Theme.space4; width: Theme.lineHair; height: parent.height; color: Theme.border }
                    Item {
                        x: page.width + 2 * Theme.space4
                        width: parent.width - x
                        height: parent.height
                        Row {
                            id: days
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: -Theme.space2
                            Repeater {
                                model: widget.week
                                Column {
                                    required property var modelData
                                    width: days.parent.width / 7
                                    spacing: Theme.space1
                                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: widget.weekdays[modelData.getDay()].slice(0, 2); textStyle: "micro"; color: Theme.textMuted }
                                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.getDate(); textStyle: widget.isToday(modelData) ? "label" : "value"; color: widget.isToday(modelData) ? Theme.text : Theme.textMuted }
                                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 14; height: Theme.lineBold; radius: 1; color: widget.isToday(modelData) ? Theme.accent : "transparent" }
                                }
                            }
                        }
                        Label { anchors.bottom: parent.bottom; text: "Week " + widget.weekNumber; textStyle: "caption"; color: Theme.textMuted }
                    }
                }
            }
            Component {
                id: tall
                Item {
                    Page { id: page; width: parent.width; height: Math.min(136, parent.height * 0.45) }
                    Rectangle { y: page.height + Theme.space3; width: parent.width; height: Theme.lineHair; color: Theme.border }
                    Column {
                        y: page.height + 2 * Theme.space3
                        width: parent.width
                        Repeater {
                            model: widget.week
                            Item {
                                required property var modelData
                                readonly property bool today: widget.isToday(modelData)
                                width: parent.width
                                height: 24
                                Rectangle { visible: parent.today; width: Theme.lineBold; height: 14; radius: 1; color: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                                Label { x: Theme.space3; anchors.verticalCenter: parent.verticalCenter; text: widget.weekdays[modelData.getDay()]; textStyle: parent.today ? "label" : "body"; color: parent.today ? Theme.text : Theme.textMuted }
                                Label { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: modelData.getDate(); textStyle: "value"; color: parent.today ? Theme.text : Theme.textMuted }
                            }
                        }
                    }
                }
            }
            Component {
                id: large
                Item {
                    Label { id: day; text: widget.weekdays[widget.now.getDay()] + ", " + widget.now.getDate() + " " + widget.months[widget.now.getMonth()]; textStyle: "aside"; color: Theme.text }
                    Item {
                        y: day.height
                        width: parent.width
                        height: parent.height - y
                        Calendar { anchors.centerIn: parent; today: widget.now }
                    }
                }
            }
        }
    }

    // The battery, drawn as one, with how long it lasts; wide also the power profile
    Component {
        id: battery
        Widget {
            id: widget
            readonly property var device: UPower.displayDevice
            readonly property bool present: !!(device && device.ready && device.isLaptopBattery)
            readonly property real charge: present ? device.percentage : 0
            readonly property bool charging: present && device.state === UPowerDeviceState.Charging
            readonly property bool draining: present && device.state === UPowerDeviceState.Discharging
            readonly property string state: !present ? "No battery" : charging ? "Charging" : draining ? "On battery" : "On power"
            readonly property string lasts: charging && device.timeToFull > 0 ? "Full in " + root.span(device.timeToFull)
                : draining && device.timeToEmpty > 0 ? root.span(device.timeToEmpty) + " left" : ""
            readonly property var profiles: PowerProfiles.hasPerformanceProfile
                ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
                : [PowerProfile.PowerSaver, PowerProfile.Balanced]
            readonly property var names: ["Power saver", "Balanced", "Performance"]

            Loader {
                anchors.fill: parent
                sourceComponent: widget.shape === "small" ? small : wide
            }
            Component {
                id: small
                Item {
                    Label { width: parent.width; text: widget.lasts || widget.state; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
                    Charge {
                        visible: widget.present
                        y: 26
                        width: parent.width
                        height: 50
                        value: widget.charge
                        charging: widget.charging
                    }
                    Row {
                        anchors.bottom: parent.bottom
                        spacing: Theme.space1
                        Label { id: big; text: widget.present ? Math.round(100 * widget.charge) : widget.names[PowerProfiles.profile] || ""; textStyle: "emblem"; color: Theme.text }
                        Label { visible: widget.present; text: "%"; textStyle: "caption"; color: Theme.textMuted; anchors.baseline: big.baseline }
                    }
                }
            }
            Component {
                id: wide
                Item {
                    Charge {
                        id: cell
                        visible: widget.present
                        width: Math.min(150, parent.width * 0.48)
                        height: 60
                        value: widget.charge
                        charging: widget.charging
                    }
                    Column {
                        x: widget.present ? cell.width + Theme.space5 : 0
                        width: parent.width - x
                        Row {
                            spacing: Theme.space1
                            Label { id: big; text: widget.present ? Math.round(100 * widget.charge) : widget.state; textStyle: "emblem"; color: Theme.text }
                            Label { visible: widget.present; text: "%"; textStyle: "caption"; color: Theme.textMuted; anchors.baseline: big.baseline }
                        }
                        Label { width: parent.width; text: widget.present ? (widget.lasts ? widget.state + ", " + widget.lasts.charAt(0).toLowerCase() + widget.lasts.slice(1) : widget.state) : "Power profile"; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
                    }
                    Segmented {
                        anchors.bottom: parent.bottom
                        model: widget.profiles.map(p => widget.names[p])
                        currentIndex: Math.max(0, widget.profiles.indexOf(PowerProfiles.profile))
                        onActivated: index => PowerProfiles.profile = widget.profiles[index]
                    }
                }
            }
        }
    }

    // A kitchen timer: the dial is set by turning it, a press in its middle starts and holds it; the lens
    // of the desktop shows it as it runs
    Component {
        id: timer
        Widget {
            id: widget
            readonly property string state: root.timerRunning ? "Running" : root.timerLeft < root.timerTotal ? "Paused" : "Turn the dial to set it"
            component Face: Dial {
                id: face
                property bool large: false
                seconds: root.timerLeft
                running: root.timerRunning
                onTurned: (seconds) => root.setTimer(seconds)
                onPressed: root.timerRunning = !root.timerRunning
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    Label { anchors.horizontalCenter: parent.horizontalCenter; text: root.clock(root.timerLeft); textStyle: face.large ? "emblem" : "title"; color: Theme.text }
                    Icon { anchors.horizontalCenter: parent.horizontalCenter; name: root.timerRunning ? "pause" : "play"; color: Theme.textMuted; size: 14 }
                }
            }
            Loader {
                anchors.fill: parent
                sourceComponent: widget.shape === "small" ? small : widget.shape === "wide" ? wide : stacked
            }
            Component { id: small; Face {} }
            Component {
                id: wide
                Item {
                    Face { id: face; width: parent.height; height: parent.height }
                    Column {
                        x: face.width + Theme.space4
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x
                        spacing: Theme.space1
                        Label { width: parent.width; text: root.timerRunning || root.timerLeft < root.timerTotal ? root.clock(root.timerLeft) + " left" : root.clock(root.timerTotal); textStyle: "subtitle"; color: Theme.text; elide: Text.ElideRight }
                        Label { width: parent.width; text: widget.state; textStyle: "caption"; color: Theme.textMuted; wrapMode: Text.Wrap }
                        Item { width: 1; height: Theme.space2 }
                        Row {
                            spacing: Theme.space1
                            Button { variant: "primary"; text: root.timerRunning ? "Pause" : "Start"; onClicked: root.timerRunning = !root.timerRunning }
                            IconButton { iconName: "rotate-cw"; enabled: root.timerLeft < root.timerTotal; onClicked: root.resetTimer() }
                        }
                    }
                }
            }
            Component {
                id: stacked
                Item {
                    Face {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width, parent.height - presets.height - Theme.space4)
                        height: width
                        large: width > 220
                    }
                    Row {
                        id: presets
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.space1
                        Repeater {
                            model: widget.shape === "large" ? [5, 15, 25, 45] : []
                            Button {
                                required property int modelData
                                variant: root.timerTotal === modelData * 60 && !root.timerRunning ? "default" : "quiet"
                                enabled: !root.timerRunning
                                text: modelData + " min"
                                onClicked: root.setTimer(modelData * 60)
                            }
                        }
                        IconButton { iconName: "rotate-cw"; enabled: root.timerLeft < root.timerTotal; onClicked: root.resetTimer() }
                    }
                }
            }
        }
    }

    // The disk of the home folder as a store that fills: the strokes of what is used lit
    Component {
        id: storage
        Widget {
            id: widget
            property real size: 0
            property real used: 0
            readonly property var free: root.amount(size - used)
            readonly property real share: size > 0 ? used / size : 0
            Process {
                id: df
                command: ["df", "-B1", "--output=size,used", Quickshell.env("HOME") || "/"]
                stdout: StdioCollector {
                    onStreamFinished: {
                        const f = text.trim().split("\n").pop().trim().split(/\s+/).map(Number)
                        if (f.length >= 2 && f[0] > 0) { widget.size = f[0]; widget.used = f[1] }
                    }
                }
            }
            Timer { interval: 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: df.running = true }

            Reading { width: parent.width; caption: "Disk"; value: widget.size > 0 ? widget.free[0] : ""; unit: widget.size > 0 ? widget.free[1] + " free" : "" }
            IconButton {
                visible: widget.shape !== "small"
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: -Theme.space2
                anchors.rightMargin: -Theme.space2
                iconName: "folder"
                onClicked: Quickshell.execDetached(["nautilus", "--new-window", Quickshell.env("HOME")])
            }
            Hatch {
                id: hatch
                anchors.bottom: foot.top
                anchors.bottomMargin: Theme.space1
                width: parent.width
                height: widget.shape === "small" ? 22 : 28
                value: widget.share
                color: widget.share > 0.95 ? Theme.error : widget.share > 0.9 ? Theme.warning : Theme.text
            }
            Item {
                id: foot
                anchors.bottom: parent.bottom
                width: parent.width
                height: 16
                Label { text: widget.size > 0 ? root.amount(widget.used).join(" ") + " used" : ""; textStyle: "caption"; color: Theme.textMuted }
                Label { anchors.right: parent.right; text: widget.size > 0 ? "of " + root.amount(widget.size).join(" ") : ""; textStyle: "caption"; color: Theme.textMuted }
            }
        }
    }

    // The network: its waves and its name, and what goes down and up over the last two minutes
    Component {
        id: network
        Widget {
            id: widget
            readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
            readonly property var wired: Networking.devices.values.find(d => d.type === DeviceType.Wired) || null
            readonly property var joined: wifi ? wifi.networks.values.find(n => n.connected) || null : null
            readonly property bool cabled: !joined && !!wired && wired.connected
            readonly property real signal: joined ? (joined.signalStrength > 1 ? joined.signalStrength / 100 : joined.signalStrength) : 0
            readonly property string name: joined ? joined.name : cabled ? "Wired" : "Not connected"
            readonly property string kind: joined ? "Wi-Fi, " + Math.round(100 * signal) + " %" : cabled ? "Cable" : "Offline"
            property real down: 0
            property real up: 0
            property var downs: []
            property var ups: []
            property var last: null
            readonly property real ceiling: Math.max(2e4, ...downs, ...ups) * 1.15

            // What the physical devices took in and sent, in bytes, from /proc/net/dev
            FileView { id: dev; path: "/proc/net/dev"; printErrors: false }
            Timer {
                interval: 2000
                running: true
                repeat: true
                triggeredOnStart: true
                onTriggered: {
                    dev.reload()
                    let rx = 0, tx = 0
                    for (const line of dev.text().split("\n").slice(2)) {
                        const f = line.trim().split(/[:\s]+/)
                        if (f.length < 10 || !/^(wl|en|eth|ww)/.test(f[0])) continue
                        rx += Number(f[1])
                        tx += Number(f[9])
                    }
                    const now = Date.now()
                    if (widget.last && now > widget.last.at) {
                        const s = (now - widget.last.at) / 1000
                        widget.down = Math.max(0, (rx - widget.last.rx) / s)
                        widget.up = Math.max(0, (tx - widget.last.tx) / s)
                        widget.downs = root.sample(widget.downs, widget.down)
                        widget.ups = root.sample(widget.ups, widget.up)
                    }
                    widget.last = { rx: rx, tx: tx, at: now }
                }
            }

            component Head: Item {
                height: 36
                Signal { id: waves; visible: !widget.cabled; width: 44; height: 33; strength: widget.signal; on: !!widget.joined }
                Icon { visible: widget.cabled; name: "globe"; size: 28; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    x: 44 + Theme.space3
                    width: parent.width - x
                    anchors.verticalCenter: parent.verticalCenter
                    Label { width: parent.width; text: widget.name; textStyle: "label"; elide: Text.ElideRight; color: widget.joined || widget.cabled ? Theme.text : Theme.textMuted }
                    Label { width: parent.width; text: widget.kind; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
                }
            }
            component Rates: Row {
                spacing: Theme.space4
                Row {
                    spacing: Theme.space1
                    Icon { name: "arrow-down"; color: Theme.text; size: 14; anchors.verticalCenter: parent.verticalCenter }
                    Label { text: root.rate(widget.down); textStyle: "value"; color: Theme.text }
                }
                Row {
                    spacing: Theme.space1
                    Icon { name: "arrow-up"; color: Theme.textMuted; size: 14; anchors.verticalCenter: parent.verticalCenter }
                    Label { text: root.rate(widget.up); textStyle: "value"; color: Theme.textMuted }
                }
            }
            component Traffic: Item {
                Trace { anchors.fill: parent; values: widget.ups; high: widget.ceiling; color: Theme.textMuted; hatched: false; marker: false }
                Trace { anchors.fill: parent; values: widget.downs; high: widget.ceiling }
            }

            Loader {
                anchors.fill: parent
                sourceComponent: widget.shape === "small" ? small : widget.shape === "wide" ? wide : stacked
            }
            Component {
                id: small
                Item {
                    Signal { visible: !widget.cabled; width: 56; height: 42; strength: widget.signal; on: !!widget.joined }
                    Icon { visible: widget.cabled; name: "globe"; size: 36; color: Theme.text }
                    Column {
                        anchors.bottom: rates.top
                        anchors.bottomMargin: Theme.space2
                        width: parent.width
                        Label { width: parent.width; text: widget.name; textStyle: "subtitle"; elide: Text.ElideRight; color: widget.joined || widget.cabled ? Theme.text : Theme.textMuted }
                        Label { width: parent.width; text: widget.kind; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
                    }
                    Column {
                        id: rates
                        anchors.bottom: parent.bottom
                        Row {
                            spacing: Theme.space1
                            Icon { name: "arrow-down"; color: Theme.text; size: 14; anchors.verticalCenter: parent.verticalCenter }
                            Label { text: root.rate(widget.down); textStyle: "value"; color: Theme.text }
                        }
                        Row {
                            spacing: Theme.space1
                            Icon { name: "arrow-up"; color: Theme.textMuted; size: 14; anchors.verticalCenter: parent.verticalCenter }
                            Label { text: root.rate(widget.up); textStyle: "value"; color: Theme.textMuted }
                        }
                    }
                }
            }
            Component {
                id: wide
                Item {
                    Head { id: head; width: Math.min(220, parent.width * 0.5) }
                    Rates { anchors.bottom: parent.bottom }
                    Traffic {
                        x: head.width + Theme.space5
                        width: parent.width - x
                        height: parent.height
                    }
                }
            }
            Component {
                id: stacked
                Item {
                    Head { id: head; width: parent.width }
                    Traffic {
                        y: head.height + Theme.space4
                        width: parent.width
                        height: parent.height - y - rates.height - Theme.space3
                    }
                    Rates { id: rates; anchors.bottom: parent.bottom }
                }
            }
        }
    }

    WidgetGrid {
        anchors.fill: parent
        arranging: root.arranging
        onDone: root.arranging = false
        backdrop: root.backdrop
        backdropArea: root.backdropArea
        types: ({
            system: { name: "System", w: 4, h: 2, minW: 2, minH: 2, maxW: 6, maxH: 5, component: system },
            playing: { name: "Now playing", w: 4, h: 2, minW: 2, minH: 2, maxW: 5, maxH: 6, component: playing },
            calendar: { name: "Calendar", w: 2, h: 2, minW: 2, minH: 2, maxW: 5, maxH: 5, component: calendar },
            timer: { name: "Timer", w: 2, h: 2, minW: 2, minH: 2, maxW: 5, maxH: 5, component: timer },
            battery: { name: "Battery", w: 2, h: 2, minW: 2, minH: 2, maxW: 4, maxH: 2, component: battery },
            storage: { name: "Storage", w: 2, h: 2, minW: 2, minH: 2, maxW: 4, maxH: 2, component: storage },
            network: { name: "Network", w: 4, h: 2, minW: 2, minH: 2, maxW: 6, maxH: 4, component: network }
        })
        layout: root.layout
        onChanged: (layout) => {
            root.layout = layout
            root.written = JSON.stringify(layout, null, 2) + "\n"
            store.setText(root.written)
        }
    }
}
