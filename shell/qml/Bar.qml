// The top bar (TopBar in StrixUI): no band of its own, its buttons on the wallpaper, those that
// belong together on one plate of smoked glass (ChipGroup). Everything in it is a button that
// answers the pointer, and none needs a hint.
// Left: search, the clock (a click shows the month under it), CPU and memory (the system
// monitor). While the clock of the desktop is in view (no window on the workspace), the bar leaves
// the time to it and keeps only the symbol of the calendar. What is playing is in the dock.
// Middle: the workspaces of Hyprland. Right: the network, Bluetooth, the volume (scrolling turns
// it), the battery when there is one, the bell with its count and power. Network, Bluetooth,
// volume, battery and power drop a quick panel under their symbol (WifiPanel, BluetoothPanel,
// SoundPanel, PowerPanel, SessionPanel) with what is needed most and the way to Settings; so does
// the phone, once one is paired (PhonePanel, its battery beside the symbol). Which
// one is open, and what folds it back, is in Popups.
// Super Shift Space hides it (ipc: bar toggle, bar open <panel>, bar close).
//
// In a theme whose layout puts the bar at the left (Look), it lifts away, its three groups one
// after the other, and the rail comes in (Rail). The quick panels and the month then stand
// beside the rail, by the button that opened them.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import Strix

Scope {
    id: root

    property bool shown: true
    /// The window of the messages (Notifications): the bell opens it
    required property var messages

    IpcHandler {
        target: "bar"
        function toggle(): void { root.shown = !root.shown }
        function open(panel: string): void {
            Popups.show(["wifi", "bluetooth", "phone", "sound", "power", "session"].indexOf(panel) >= 0 || (panel === "update" && root.updateReady) ? panel : "session", Popups.here())
        }
        /// The session panel with its question: "log-out", "restart" or "shut-down"
        function ask(what: string): void { Popups.ask(what) }
        function close(): void { Popups.close() }
        function isOpen(): string { return root.drop }
    }

    /// The quick panel under a symbol: "", "update", "wifi", "bluetooth", "phone", "sound", "power" or "session"
    readonly property var drops: ["update", "wifi", "bluetooth", "phone", "sound", "power", "session"]
    readonly property string drop: root.drops.indexOf(Popups.current) >= 0 ? Popups.current : ""
    // Hidden, the bar takes what hangs from it along
    onShownChanged: if (!shown && Popups.current !== "media") Popups.close()

    /// The rail of every screen that has one, by the name of the screen
    property var rails: ({})
    function railCame(screen, rail) {
        const all = Object.assign({}, root.rails)
        all[screen] = rail
        root.rails = all
    }
    function railLeft(screen) {
        const all = Object.assign({}, root.rails)
        delete all[screen]
        root.rails = all
    }
    // What hangs from the bar does not travel with it: it folds back when the bar moves
    Connections {
        target: Look
        function onSideChanged() { Popups.close() }
    }

    /// A share as a figure of two places: a figure space in front of a single digit keeps the
    /// button as wide as it was
    function figure(share) {
        const percent = Math.round(share * 100)
        return (percent < 10 ? "\u2007" : "") + percent + "%"
    }

    function settings(page) {
        Popups.close()
        Quickshell.execDetached(["strix-settings", page])
    }

    SystemClock { id: clock; precision: SystemClock.Minutes }

    // The network: the Wi-Fi it is connected to, else a cable, else offline
    readonly property string network: {
        const devices = Networking.devices.values
        const wifi = devices.find(d => d.type === DeviceType.Wifi && d.connected)
        if (wifi) {
            const net = wifi.networks.values.find(n => n.connected)
            return net ? net.name : "Wi-Fi"
        }
        if (devices.some(d => d.type === DeviceType.Wired && d.connected)) return "Wired"
        return "Offline"
    }
    readonly property bool cable: root.network === "Wired"
    /// Its symbol: the network one is on, or that there is none
    readonly property string networkIcon: root.network === "Offline" ? "wifi-off" : root.cable ? "globe" : "wifi"

    // The volume of the default output
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: root.sink ? [root.sink] : [] }
    readonly property real volume: root.sink && root.sink.audio ? root.sink.audio.volume : 0
    readonly property bool muted: !!(root.sink && root.sink.audio && root.sink.audio.muted)
    readonly property string volumeIcon: root.muted || Math.round(root.volume * 100) === 0 ? "volume-x" : "volume-2"

    // Bluetooth, when the machine has it
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property int btConnected: root.adapter ? root.adapter.devices.values.filter(d => d.connected).length : 0

    // The battery, on a laptop
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: !!(root.battery && root.battery.ready && root.battery.isLaptopBattery)
    readonly property real charge: root.hasBattery ? (root.battery.percentage > 1 ? root.battery.percentage / 100 : root.battery.percentage) : 0
    readonly property bool charging: root.hasBattery && (root.battery.state === UPowerDeviceState.Charging
        || root.battery.state === UPowerDeviceState.FullyCharged || root.battery.state === UPowerDeviceState.PendingCharge)

    // A screen recording of this session runs: the bar shows a red mark that stops it. While it
    // does, strix-capture keeps a file with the number of the recorder and since when it runs
    readonly property bool recording: root.recordingSince > 0
    property real recordingSince: 0
    readonly property int recordingSeconds: root.recording ? Math.max(0, Math.round((seconds.date.getTime() - root.recordingSince) / 1000)) : 0
    SystemClock { id: seconds; enabled: root.recording; precision: SystemClock.Seconds }
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/recording"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.recordingSince = 1000 * Number(text().trim().split(" ")[1]) || 0
        onLoadFailed: root.recordingSince = 0
    }

    // The apps that record from the microphone right now (the streams linked to the default source)
    PwNodeLinkTracker { id: microphone; node: Pipewire.defaultAudioSource }
    readonly property bool listening: microphone.linkGroups.some(g => g.target && g.target.isStream)

    // Staying awake (strix-idle awake): nothing dims, locks or sleeps by itself. The cup of the bar
    // switches it and gives way to the open eye for as long. Read at the start and whenever the
    // power panel opens: it is also switched from a terminal, and from the phone, which the link tells
    property bool awake: false
    Process {
        id: readAwake
        command: ["strix-idle", "awake", "state"]
        running: true
        stdout: StdioCollector { onStreamFinished: root.awake = text.trim() === "on" }
    }
    /// It was switched, here or on the phone: a line says so, once
    function awakeIs(on) {
        if (root.awake === on) return
        root.awake = on
        Pill.say("coffee", on ? "Staying awake" : "Resting again", on ? "-eye" : "-eye-off")
    }
    function stayAwake(on) {
        root.awakeIs(on)
        Quickshell.execDetached(["strix-idle", "awake", on ? "on" : "off"])
    }
    onDropChanged: if (drop === "power") readAwake.running = true
    Connections {
        target: PhoneLink
        function onAwakeSet(on) { root.awakeIs(on) }
    }

    // CPU from /proc/stat, memory from /proc/meminfo, every two seconds
    property real cpu: 0
    property real memory: 0
    property var lastCpu: null

    // A newer version of the distribution (strix-update-check, every hour): a mark in the bar
    property var update: null
    property string updateText: ""
    FileView {
        id: updateFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/update.json"
        printErrors: false
        onLoaded: {
            if (text() === root.updateText) return
            root.updateText = text()
            try { root.update = JSON.parse(root.updateText) } catch (e) { root.update = null }
        }
    }
    readonly property bool updateReady: !!(root.update && root.update.available)
    onUpdateReadyChanged: if (!updateReady && root.drop === "update") Popups.close()

    // The layout of the keyboard, once it was switched (Alt Shift with several layouts in
    // Settings › Input): the bar names it
    property string layout: ""
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activelayout") root.layout = event.data.split(",").pop()
        }
    }

    FileView { id: stat; path: "/proc/stat" }
    FileView { id: meminfo; path: "/proc/meminfo" }
    Timer {
        interval: 2000
        // Also while the bar is hidden: the update is looked after here too
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            updateFile.reload()
            stat.reload()
            meminfo.reload()
            const line = stat.text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number)
            const idle = line[3] + (line[4] || 0)
            const total = line.reduce((a, b) => a + b, 0)
            if (root.lastCpu) {
                const dt = total - root.lastCpu.total
                root.cpu = dt > 0 ? 1 - (idle - root.lastCpu.idle) / dt : 0
            }
            root.lastCpu = { idle: idle, total: total }
            const m = {}
            for (const l of meminfo.text().split("\n")) {
                const p = l.split(/:\s+/)
                if (p.length === 2) m[p[0]] = parseInt(p[1])
            }
            if (m.MemTotal) root.memory = 1 - (m.MemAvailable || 0) / m.MemTotal
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: bar
            required property var modelData
            screen: modelData
            visible: root.shown

            WlrLayershell.namespace: "strix-bar"
            // A panel that hangs from the bar takes typing (the password of a Wi-Fi network):
            // Hyprland gives the layer the keyboard through the focus grab while one is open
            WlrLayershell.keyboardFocus: Popups.open && Popups.screen === bar.modelData.name ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            anchors { top: true; left: true; right: true }
            implicitHeight: Theme.barHeight
            exclusiveZone: Math.round(Look.top)
            color: "transparent"
            // Lifted away, it takes no click from what lies under it
            mask: Region {
                width: bar.width
                height: Look.side ? 0 : bar.height
            }

            /// A button of the bar, with its name under it for whoever does not know the symbol
            component NamedChip: Chip {
                id: chip
                property string name
                plate: false
                Hint { of: chip; text: chip.name }
            }

            /// The rail of this screen while the bar is at the left, else null
            readonly property var rail: Look.side ? root.rails[modelData.name] || null : null
            /// How far a group of the bar has lifted away (0 to 1); later groups follow
            function lifted(turn) { return Math.max(0, Math.min(1, Look.topGone * 1.5 - turn * 0.25)) }

            // Everything that is seen, on one stage: a press runs across the bar (StrixUI,
            // motion.md). The keys the bar gets while something hangs
            // from it go to Popups from here, whichever button has the focus
            Stage {
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => Popups.key(event)

                // The picture between the buttons is the desktop: a click there folds back what
                // is open
                MouseArea {
                    anchors.fill: parent
                    onPressed: Popups.close()
                }

                // Every part of the bar is a button on smoked glass, as high as every control, two
                // steps from the edge of the screen. Buttons that belong together share one plate,
                // parted by hair lines (ChipGroup): fewer plates, and every plate draws a shadow
                Row {
                    id: leftRow
                    anchors { left: parent.left; leftMargin: Theme.space2; bottom: parent.bottom }
                    spacing: Theme.space1
                    opacity: 1 - bar.lifted(0)
                    transform: Translate { y: -Theme.barHeight * bar.lifted(0) }

                    ChipGroup {
                        id: leftGroup
                        hangs: !bar.rail && calendarPresence.present
                        NamedChip {
                            name: "Search"
                            iconName: "search"
                            onClicked: { Popups.close(); Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "search", "toggle"]) }
                        }
                        NamedChip {
                            id: clockButton
                            name: iconName !== "" ? "Calendar" : ""
                            open: bar.calendarHere
                            iconName: bar.clockOnDesktop ? "calendar" : ""
                            text: bar.clockOnDesktop ? "" : Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
                            onClicked: Popups.toggle("calendar", bar.modelData.name)
                            Behavior on implicitWidth { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                        }
                        // CPU and memory are one button: the system monitor (btop, strix-monitor)
                        NamedChip {
                            id: load
                            name: "System monitor"
                            onClicked: { Popups.close(); Quickshell.execDetached(["strix-monitor"]) }
                            Icon { name: "cpu"; color: load.symbolInk; hovered: load.hovered; anchors.verticalCenter: parent.verticalCenter }
                            Label { textStyle: "value"; text: root.figure(root.cpu); anchors.verticalCenter: parent.verticalCenter }
                            Icon { name: "memory-stick"; color: load.symbolInk; hovered: load.hovered; anchors.verticalCenter: parent.verticalCenter }
                            Label { textStyle: "value"; text: root.figure(root.memory); anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }

                // The desktops from the first one on; on Desktop 0 none of them is lit
                Workspaces {
                    id: desks
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                    opacity: 1 - bar.lifted(1)
                    transform: Translate { y: -Theme.barHeight * bar.lifted(1) }
                    count: Math.max(5, ...Hyprland.workspaces.values.map(w => Desks.number(w.id)))
                    current: Desks.number(Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : Desks.workspace(1)) - 1
                    used: Hyprland.workspaces.values.filter(w => Desks.number(w.id) > 0).map(w => Desks.number(w.id) - 1)
                    onActivated: index => Desks.go(index + 1)
                    // The wheel goes to the desktop before or after
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse
                        onWheel: event => {
                            const to = parent.current + (event.angleDelta.y > 0 ? -1 : 1)
                            if (event.angleDelta.y === 0) return
                            if (to >= 0 && to < parent.count) parent.activated(to)
                        }
                    }
                }
                // The mark of Aperture left of them: it brings GLaDOS's sheet down
                ZeroMark {
                    anchors { right: desks.left; rightMargin: Theme.space2; verticalCenter: desks.verticalCenter }
                    active: Desks.atZero
                    onClicked: Desks.goZero()
                    opacity: 1 - bar.lifted(1)
                    transform: Translate { y: -Theme.barHeight * bar.lifted(1) }
                }

                Row {
                    id: rightRow
                    anchors { right: parent.right; rightMargin: Theme.space2; bottom: parent.bottom }
                    spacing: Theme.space1
                    opacity: 1 - bar.lifted(2)
                    transform: Translate { y: -Theme.barHeight * bar.lifted(2) }

                    // The state of the machine
                    ChipGroup {
                        id: stateGroup
                        hangs: dropWindow.hung === stateGroup
                        // The keyboard layout, when there is more than one to tell apart: a click
                        // switches to the next one, like Alt Shift
                        NamedChip {
                            name: "Next keyboard layout"
                            visible: root.layout !== ""
                            // look: capitals because a layout is known by its code, as on the caps of the keys
                            text: root.layout.slice(0, 2).toUpperCase()
                            onClicked: Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"])
                        }
                        // A newer version is there: the mark drops what changed and installs it
                        NamedChip {
                            id: upd
                            name: "A newer version is ready"
                            visible: root.updateReady
                            iconName: "download"
                            on: true
                            open: bar.dropHere === "update"
                            onClicked: Popups.toggle("update", bar.modelData.name)
                        }
                        NamedChip {
                            id: net
                            name: "Network"
                            iconName: root.networkIcon
                            text: root.network.length > 20 ? root.network.slice(0, 19) + "…" : root.network
                            faint: root.network === "Offline"
                            open: bar.dropHere === "wifi"
                            onClicked: Popups.toggle("wifi", bar.modelData.name)
                        }
                        NamedChip {
                            id: bt
                            name: "Bluetooth"
                            visible: root.adapter !== null
                            iconName: "bluetooth"
                            text: root.btConnected > 0 ? String(root.btConnected) : ""
                            faint: !(root.adapter && root.adapter.enabled)
                            open: bar.dropHere === "bluetooth"
                            onClicked: Popups.toggle("bluetooth", bar.modelData.name)
                        }
                        NamedChip {
                            id: phone
                            name: "Phone"
                            visible: PhoneLink.devices.length > 0
                            // a microphone that is live shows as one
                            iconName: PhoneLink.microphone ? "mic" : "smartphone"
                            text: PhoneLink.phone && PhoneLink.phone.battery !== null && PhoneLink.phone.battery !== undefined
                                ? PhoneLink.phone.battery + "%" : ""
                            faint: PhoneLink.phone === null
                            open: bar.dropHere === "phone"
                            onClicked: Popups.toggle("phone", bar.modelData.name)
                            // What the phone left in the inbox and nobody has looked at yet
                            Badge {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: PhoneLink.inbox.unread > 0
                                kind: "count"
                                text: String(PhoneLink.inbox.unread)
                            }
                        }
                        NamedChip {
                            id: vol
                            name: "Sound"
                            iconName: root.volumeIcon
                            text: root.muted ? "" : Math.round(root.volume * 100) + "%"
                            faint: root.muted
                            open: bar.dropHere === "sound"
                            onClicked: Popups.toggle("sound", bar.modelData.name)
                            // The middle button mutes, scrolling turns the volume in steps of 5 %
                            TapHandler {
                                acceptedButtons: Qt.MiddleButton
                                onTapped: if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
                            }
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: event => {
                                    if (!root.sink || !root.sink.audio) return
                                    const step = event.angleDelta.y > 0 ? 0.05 : event.angleDelta.y < 0 ? -0.05 : 0
                                    root.sink.audio.muted = false
                                    root.sink.audio.volume = Math.max(0, Math.min(1, root.sink.audio.volume + step))
                                }
                            }
                        }
                        NamedChip {
                            id: bat
                            name: "Power"
                            visible: root.hasBattery
                            iconName: root.charging ? "battery-charging" : "battery-medium"
                            text: Math.round(root.charge * 100) + "%"
                            open: bar.dropHere === "power"
                            onClicked: Popups.toggle("power", bar.modelData.name)
                            // Scrolling turns the brightness of the screen, with its mark on the screen
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: event => {
                                    if (event.angleDelta.y !== 0)
                                        Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "osd", "brightness", event.angleDelta.y > 0 ? "5%+" : "5%-"])
                                }
                            }
                        }
                        // While a recording runs: a dot that blinks with the seconds, and the
                        // time; a click stops it
                        NamedChip {
                            id: rec
                            name: "Stop the recording"
                            visible: root.recording
                            onClicked: { Popups.close(); Quickshell.execDetached(["strix-capture", "stop"]) }
                            Rectangle {
                                width: Theme.space2
                                height: Theme.space2
                                radius: width / 2
                                color: Theme.error
                                anchors.verticalCenter: parent.verticalCenter
                                // One picture a second: a soft pulse would draw the bar, and all
                                // that is recorded with it, at the full rate of the screen
                                opacity: Theme.reducedMotion || root.recordingSeconds % 2 === 0 ? 1 : 0.35
                            }
                            Label {
                                id: since
                                textStyle: "value"
                                // One width for the time and for Stop, so the bar beside it stands still
                                TextMetrics { id: widest; font: since.font; text: "00:00" }
                                width: Math.max(Math.ceil(widest.advanceWidth), implicitWidth)
                                color: rec.hovered ? Theme.text : Theme.error
                                anchors.verticalCenter: parent.verticalCenter
                                text: rec.hovered ? "Stop"
                                    : Math.floor(root.recordingSeconds / 60) + ":" + ("0" + root.recordingSeconds % 60).slice(-2)
                            }
                        }
                        // An app listens to the microphone: the mark says so, a click shows the sound panel
                        NamedChip {
                            name: "An app listens to the microphone"
                            visible: root.listening
                            iconName: "mic"
                            on: true
                            onClicked: Popups.toggle("sound", bar.modelData.name)
                        }
                    }
                    // The tray, staying awake, the messages and the way out
                    ChipGroup {
                        id: wayGroup
                        hangs: dropWindow.hung === wayGroup
                        Tray {
                            plate: false
                            window: bar
                            screenName: bar.modelData.name
                        }
                        NamedChip {
                            name: root.awake ? "Let the desktop rest again" : "Stay awake"
                            // A theme without drawings (the guest of Desktop 0) keeps the cup
                            iconName: eye.there ? "" : "coffee"
                            on: root.awake
                            onClicked: { Popups.close(); Sounds.switched(!root.awake); root.stayAwake(!root.awake) }
                            // In the room of a symbol, so nothing beside it moves
                            Item {
                                visible: eye.there
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.icon
                                height: Theme.icon
                                Drawing {
                                    id: eye
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    piece: "-eye-small"
                                    needed: root.awake
                                }
                            }
                        }
                        NamedChip {
                            name: "Notifications"
                            iconName: "bell"
                            text: Notifs.count > 0 ? String(Notifs.count) : ""
                            open: bar.messagesHere
                            onClicked: Popups.toggle("notifications", bar.modelData.name)
                        }
                        NamedChip {
                            id: powerButton
                            name: "Log out or shut down"
                            iconName: "power"
                            open: bar.dropHere === "session"
                            onClicked: Popups.toggle("session", bar.modelData.name)
                        }
                    }
                }
            }

            /// The clock of the desktop shows the time and the date on this screen: it is switched on
            /// and no window stands on the workspace (as DesktopClock.bare)
            readonly property bool clockOnDesktop: {
                if (!Desktop.clock) return false
                const monitor = Hyprland.monitorFor(bar.modelData)
                const workspace = monitor ? monitor.activeWorkspace : null
                return !workspace || workspace.toplevels.values.length === 0
            }

            // The calendar under the clock, folded back like a quick panel
            readonly property bool calendarHere: Popups.shows("calendar", bar.modelData.name)
            PopupWindow {
                id: calendarWindow
                visible: root.shown && calendarPresence.present
                // Under the clock of the bar, or beside the time of the rail
                anchor.window: bar.rail || bar
                // The month hangs from the plate of the clock: flush under it, its left edge the plate's.
                // The window is larger than it, as that of the quick panels below. The rail is asked
                // where its time stands as the month opens: it does not say when its pieces move
                anchor.adjustment: PopupAdjustment.None
                readonly property real plateX: bar.rail ? Look.rail : leftRow.x + leftGroup.x
                readonly property real plateY: !bar.rail ? bar.height : !calendarPresence.present ? 0
                    : Math.max(Theme.space2, Math.min(bar.rail.height - monthPlate.height - Theme.space2, bar.rail.spot("calendar")))
                readonly property real left: bar.rail ? 0 : Math.min(Theme.space7, plateX)
                readonly property real top: bar.rail ? Math.min(Theme.space5, plateY) : 0
                anchor.rect.x: plateX - left
                anchor.rect.y: plateY - top
                implicitWidth: left + monthPlate.width + Theme.space7
                implicitHeight: top + monthPlate.height + Theme.space7
                mask: Region { x: calendarWindow.left; y: calendarWindow.top; width: monthPlate.width; height: monthPlate.height }
                color: "transparent"

                Presence { id: calendarPresence; open: bar.calendarHere }
                // The month is cut in from the clock that opened it
                Connections {
                    target: calendarPresence
                    function onOpenChanged() {
                        if (calendarPresence.open) monthPlate.engrave(bar.rail ? 0 : clockButton.width / 2, bar.rail ? Theme.control / 2 : 0)
                    }
                }

                Surface {
                    id: monthPlate
                    x: calendarWindow.left
                    y: calendarWindow.top
                    stage: true
                    width: Math.max(month.width + 2 * Theme.space3, bar.rail ? 0 : leftGroup.width)
                    height: month.height + 2 * Theme.space3
                    squareTopLeft: !bar.rail
                    squareTopRight: !bar.rail && width <= leftGroup.width
                    elevation: "panel"
                    // The month stands one step and a half inside, its arrows near the corner
                    inset: Theme.space3
                    opacity: calendarPresence.shown
                    transform: Translate {
                        x: bar.rail ? -Theme.space2 * (1 - calendarPresence.shown) : 0
                        y: bar.rail ? 0 : -Theme.space2 * (1 - calendarPresence.shown)
                    }
                    focus: true
                    Keys.onPressed: event => Popups.key(event)
                    WayOut {
                        name: "calendar"
                        open: bar.calendarHere
                        windows: bar.rail ? [bar, calendarWindow, bar.rail] : [bar, calendarWindow]
                        first: monthPlate
                        here: bar.modelData.name === Popups.here()
                        onAsked: Popups.show("calendar", bar.modelData.name)
                        onDismissed: Popups.leave(["calendar"], bar.modelData.name)
                    }
                    Calendar {
                        id: month
                        x: Theme.space3
                        y: Theme.space3
                        today: clock.date
                    }
                }
            }

            // ---------------------------------------------------------------- the quick panels
            readonly property string dropHere: Popups.screen === bar.modelData.name ? root.drop : ""
            /// What the popup shows; stays while it folds back
            property string dropShowing: "wifi"
            /// Another panel while one is open: the panel turns over to it like a card; else it is
            /// cut in from its button like an engraving
            onDropHereChanged: {
                if (dropHere === "") return
                if (dropPresence.shown > 0.5 && dropShowing !== dropHere) {
                    const next = dropHere
                    dropTurn.over(() => bar.dropShowing = next)
                } else {
                    dropShowing = dropHere
                    dropCut.play(bar.rail ? 0 : dropWindow.body.width - dropWindow.source.width / 2, bar.rail ? Theme.control / 2 : 0)
                }
            }

            // The messages are a window of their own (Notifications). While the bell has them
            // open, a click on the bar is none beside them
            readonly property bool messagesHere: Popups.shows("notifications", bar.modelData.name)
            Binding {
                target: root.messages
                property: "beside"
                value: bar.rail ? [bar, bar.rail] : [bar]
                when: bar.messagesHere
            }

            PopupWindow {
                id: dropWindow
                readonly property Item source: ({ update: upd, wifi: net, bluetooth: bt, phone: phone, sound: vol, power: bat, session: powerButton })[bar.dropShowing] || powerButton
                readonly property Item body: ({ update: updateDrop, wifi: wifiDrop, bluetooth: btDrop, phone: phoneDrop, sound: soundDrop, power: powerDrop, session: sessionDrop })[bar.dropShowing] || sessionDrop

                /// The plate of the bar its button stands on: the panel hangs from it
                readonly property Item group: bar.dropShowing === "session" ? wayGroup : stateGroup
                /// That plate, while the panel hangs from it: its lower corners are square then
                readonly property Item hung: !bar.rail && dropPresence.present ? group : null

                visible: root.shown && dropPresence.present
                // Flush under its plate, its right edge the plate's and as wide as the plate at
                // least, so the plate goes on downwards; with the rail beside its button there, no
                // lower than the screen has room
                anchor.window: bar.rail || bar
                readonly property real plateWidth: bar.rail ? body.implicitWidth : Math.max(body.implicitWidth, group.width)
                readonly property real plateX: bar.rail ? Look.rail : Math.max(Theme.space2, rightRow.x + group.x + group.width - plateWidth)
                readonly property real plateY: bar.rail
                    ? Math.max(Theme.space2, Math.min(bar.rail.height - body.height - Theme.space2, bar.rail.spot(bar.dropShowing)))
                    : bar.height
                /// The room around it for its shadow, as far as the screen goes. Only the panel takes
                /// the pointer, so a click beside it reaches what is there and folds it back. It
                /// stands where it is told: a window close to the edge would be pushed away from it
                anchor.adjustment: PopupAdjustment.None
                readonly property real left: bar.rail ? 0 : Math.min(Theme.space7, plateX)
                readonly property real right: Math.min(Theme.space7, bar.modelData.width - plateX - plateWidth)
                readonly property real top: bar.rail ? Math.min(Theme.space5, plateY) : 0
                readonly property real below: Math.max(0, Math.min(Theme.space7, bar.modelData.height - plateY - body.height))
                anchor.rect.x: plateX - left
                anchor.rect.y: plateY - top
                implicitWidth: left + plateWidth + right
                implicitHeight: top + body.height + below
                mask: Region { x: dropWindow.left; y: dropWindow.top; width: dropWindow.plateWidth; height: dropWindow.body.height }
                color: "transparent"
                /// Which corners join the plate of the bar
                readonly property string joins: bar.rail ? "none" : plateWidth <= group.width ? "both" : "right"

                Presence { id: dropPresence; open: bar.dropHere !== "" }

                Stage {
                    id: dropStage
                    x: dropWindow.left
                    y: dropWindow.top
                    width: dropWindow.plateWidth
                    height: dropWindow.body.height
                    opacity: dropPresence.shown
                    focus: true
                    Keys.onPressed: event => Popups.key(event)
                    WayOut {
                        name: bar.dropHere
                        names: root.drops.filter(n => n !== "update" || root.updateReady)
                        open: bar.dropHere !== ""
                        windows: bar.rail ? [bar, dropWindow, bar.rail] : [bar, dropWindow]
                        // A question is where the answer is
                        first: bar.dropShowing === "session" && sessionDrop.answer ? sessionDrop.answer : dropStage
                        arrows: true
                        here: bar.modelData.name === Popups.here()
                        onAsked: which => Popups.show(which, bar.modelData.name)
                        onDismissed: Popups.leave(root.drops, bar.modelData.name)
                    }
                    transform: [dropTurn.scaling, dropShift]
                    Translate {
                        id: dropShift
                        x: bar.rail ? -Theme.space2 * (1 - dropPresence.shown) : 0
                        y: bar.rail ? 0 : -Theme.space2 * (1 - dropPresence.shown)
                    }
                    layer.enabled: dropCut.running
                    layer.effect: dropCut.effect
                    Engrave { id: dropCut; hold: Theme.durFast }
                    Turn { id: dropTurn; target: dropStage; apply: false }

                    UpdatePanel {
                        id: updateDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "update"
                        update: root.update
                        onDone: Popups.close()
                    }
                    WifiPanel {
                        id: wifiDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "wifi"
                        active: bar.dropHere === "wifi"
                        onSettings: page => root.settings(page)
                    }
                    BluetoothPanel {
                        id: btDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "bluetooth"
                        active: bar.dropHere === "bluetooth"
                        onSettings: page => root.settings(page)
                    }
                    PhonePanel {
                        id: phoneDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "phone"
                        onSettings: page => root.settings(page)
                    }
                    SoundPanel {
                        id: soundDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "sound"
                        onSettings: page => root.settings(page)
                    }
                    PowerPanel {
                        id: powerDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "power"
                        active: bar.dropHere === "power"
                        awake: root.awake
                        onStayAwake: on => root.stayAwake(on)
                        onSettings: page => root.settings(page)
                    }
                    SessionPanel {
                        id: sessionDrop
                        width: dropStage.width
                        joins: dropWindow.joins
                        visible: bar.dropShowing === "session"
                        onDone: Popups.close()
                        onSettings: page => root.settings(page)
                    }
                }
            }
        }
    }

    // The rail of every screen, for a layout with the bar at the left
    Variants {
        model: Quickshell.screens
        Rail { hub: root }
    }
}
