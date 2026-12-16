// The widgets of the desktop on their grid (WidgetGrid in StrixUI), over the plate. Each covers
// whole cells and stands anywhere. Arranging puts them on, takes them off, moves and sizes them:
// a right click on the desktop starts it, as do Super Shift W, "Arrange widgets" in the search,
// Settings › Themes and `widgets arrange` (ipc); Done on the shelf, or the same again, ends it.
// The types: the system, what is playing, the month, the battery, a timer (which the lens of the
// desktop shows as it runs, `job`), the disk and the network.
// The layout is ~/.config/strix/widgets.json, watched, so a change by hand or by the assistant
// shows at once:
//   [{ "id": "system", "type": "system", "col": 0, "row": 0, "w": 4, "h": 2, "folded": false }]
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

    // The timer runs here, not in its widget, so it goes on while the widget is folded or off
    property int timerTotal: 25 * 60
    property int timerLeft: timerTotal
    property bool timerRunning: false
    /// A running job for the lens of the desktop: its share from 0 to 1 (below 0: none), who, what
    readonly property real job: timerRunning || timerLeft < timerTotal ? 1 - timerLeft / timerTotal : -1
    readonly property string jobTitle: "Timer"
    readonly property string jobText: root.clock(timerLeft) + (timerRunning ? " left" : " left, paused")
    function clock(seconds) { return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0") }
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
            else if (what === "reset") { root.timerRunning = false; root.timerLeft = root.timerTotal }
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

    // Processor and memory, read while the widget is on the desktop
    Component {
        id: system
        Widget {
            id: widget
            title: "System"
            summary: Math.round(100 * load) + " % processor"
            property real load: 0
            property real memory: 0
            property var last: null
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
                    const cpu = (stat.text().split("\n")[0] || "").trim().split(/\s+/).slice(1).map(Number)
                    if (cpu.length >= 5) {
                        const idle = cpu[3] + cpu[4], total = cpu.reduce((a, b) => a + b, 0)
                        if (widget.last && total > widget.last.total)
                            widget.load = 1 - (idle - widget.last.idle) / (total - widget.last.total)
                        widget.last = { idle: idle, total: total }
                    }
                    const mem = {}
                    for (const line of meminfo.text().split("\n")) {
                        const m = line.match(/^(\w+):\s+(\d+)/)
                        if (m) mem[m[1]] = Number(m[2])
                    }
                    if (mem.MemTotal) widget.memory = 1 - (mem.MemAvailable || 0) / mem.MemTotal
                }
            }
            Column {
                width: parent.width
                spacing: Theme.space3
                ProgressBar { width: parent.width; label: "Processor"; valueText: Math.round(100 * widget.load) + " %"; value: widget.load }
                ProgressBar { width: parent.width; label: "Memory"; valueText: Math.round(100 * widget.memory) + " %"; value: widget.memory }
            }
        }
    }

    // What is playing, with the buttons to hold it and to skip
    Component {
        id: playing
        Widget {
            id: widget
            readonly property var player: {
                const players = Mpris.players.values
                return players.find(p => p.isPlaying) || players[0] || null
            }
            title: "Now playing"
            summary: !player ? "Nothing" : player.isPlaying ? "Playing" : "Paused"
            Column {
                width: parent.width
                spacing: Theme.space2
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: widget.player ? widget.player.trackTitle || widget.player.identity : "Nothing is playing"
                    textStyle: "subtitle"
                }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    visible: text !== ""
                    text: widget.player ? widget.player.trackArtist : ""
                    textStyle: "caption"
                    color: Theme.textMuted
                }
                Row {
                    spacing: Theme.space1
                    IconButton { iconName: "skip-back"; enabled: !!widget.player && widget.player.canGoPrevious; onClicked: widget.player.previous() }
                    IconButton { iconName: widget.player && widget.player.isPlaying ? "pause" : "play"; enabled: !!widget.player && widget.player.canTogglePlaying; onClicked: widget.player.togglePlaying() }
                    IconButton { iconName: "skip-forward"; enabled: !!widget.player && widget.player.canGoNext; onClicked: widget.player.next() }
                }
            }
        }
    }

    // The month, today marked
    Component {
        id: calendar
        Widget {
            id: widget
            property date now: new Date()
            Timer { interval: 60000; running: true; repeat: true; onTriggered: widget.now = new Date() }
            title: "Calendar"
            summary: widget.now.toLocaleDateString(Qt.locale("en_GB"), "d MMMM")
            Calendar { today: widget.now }
        }
    }

    // How full the battery is and how long that lasts
    Component {
        id: battery
        Widget {
            id: widget
            readonly property var device: UPower.displayDevice
            readonly property bool present: !!(device && device.ready && device.isLaptopBattery)
            readonly property real charge: present ? device.percentage : 0
            function span(seconds) {
                const h = Math.floor(seconds / 3600), m = Math.round((seconds % 3600) / 60)
                return h > 0 ? h + " h " + m + " min" : m + " min"
            }
            title: "Battery"
            summary: present ? Math.round(100 * charge) + " %" : "None"
            Column {
                width: parent.width
                spacing: Theme.space2
                ProgressBar {
                    width: parent.width
                    label: !widget.present ? "No battery" : widget.device.state === UPowerDeviceState.Charging ? "Charging" : widget.device.state === UPowerDeviceState.Discharging ? "On battery" : "On power"
                    valueText: widget.present ? Math.round(100 * widget.charge) + " %" : ""
                    value: widget.charge
                }
                Label {
                    visible: text !== ""
                    textStyle: "caption"
                    color: Theme.textMuted
                    text: !widget.present ? "" : widget.device.state === UPowerDeviceState.Charging && widget.device.timeToFull > 0 ? "Full in " + widget.span(widget.device.timeToFull)
                        : widget.device.state === UPowerDeviceState.Discharging && widget.device.timeToEmpty > 0 ? widget.span(widget.device.timeToEmpty) + " left" : ""
                }
            }
        }
    }

    // A timer of 25 minutes; the lens of the desktop shows it as it runs
    Component {
        id: timer
        Widget {
            title: "Timer"
            summary: root.timerRunning ? "Running" : root.timerLeft < root.timerTotal ? "Paused" : root.clock(root.timerTotal)
            Column {
                width: parent.width
                spacing: Theme.space2
                Label { text: root.clock(root.timerLeft); textStyle: "emblem" }
                Row {
                    spacing: Theme.space1
                    Button { variant: "primary"; text: root.timerRunning ? "Pause" : "Start"; onClicked: root.timerRunning = !root.timerRunning }
                    Button { variant: "quiet"; text: "Reset"; enabled: root.timerLeft < root.timerTotal; onClicked: { root.timerRunning = false; root.timerLeft = root.timerTotal } }
                    Button { variant: "quiet"; text: "5 min more"; onClicked: { root.timerTotal += 300; root.timerLeft += 300 } }
                }
            }
        }
    }

    // What the disk of the home folder holds
    Component {
        id: storage
        Widget {
            id: widget
            property real size: 0
            property real used: 0
            function amount(bytes) { return bytes >= 1e12 ? (bytes / 1e12).toFixed(1) + " TB" : Math.round(bytes / 1e9) + " GB" }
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
            title: "Storage"
            summary: widget.size > 0 ? widget.amount(widget.size - widget.used) + " free" : ""
            ProgressBar {
                width: parent.width
                label: "Home"
                valueText: widget.size > 0 ? widget.amount(widget.used) + " of " + widget.amount(widget.size) : ""
                value: widget.size > 0 ? widget.used / widget.size : 0
            }
        }
    }

    // The network the machine is on
    Component {
        id: network
        Widget {
            id: widget
            readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
            readonly property var wired: Networking.devices.values.find(d => d.type === DeviceType.Wired) || null
            readonly property var joined: wifi ? wifi.networks.values.find(n => n.connected) || null : null
            readonly property real signal: joined ? (joined.signalStrength > 1 ? joined.signalStrength / 100 : joined.signalStrength) : 0
            title: "Network"
            summary: joined ? "Wi-Fi" : wired && wired.connected ? "Wired" : "Offline"
            Column {
                width: parent.width
                spacing: Theme.space2
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    textStyle: "subtitle"
                    text: widget.joined ? widget.joined.name : widget.wired && widget.wired.connected ? "Wired" : "Not connected"
                }
                ProgressBar {
                    visible: !!widget.joined
                    width: parent.width
                    label: "Signal"
                    valueText: Math.round(100 * widget.signal) + " %"
                    value: widget.signal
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
            system: { name: "System", w: 4, h: 2, component: system },
            playing: { name: "Now playing", w: 4, h: 2, component: playing },
            calendar: { name: "Calendar", w: 4, h: 4, component: calendar },
            timer: { name: "Timer", w: 4, h: 2, component: timer },
            battery: { name: "Battery", w: 4, h: 2, component: battery },
            storage: { name: "Storage", w: 4, h: 2, component: storage },
            network: { name: "Network", w: 4, h: 2, component: network }
        })
        layout: root.layout
        onChanged: (layout) => {
            root.layout = layout
            root.written = JSON.stringify(layout, null, 2) + "\n"
            store.setText(root.written)
        }
    }
}
