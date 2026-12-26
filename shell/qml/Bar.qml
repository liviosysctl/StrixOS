// The top bar: the frame at the upper side of the screen (Frame), deeper in its middle, with the buttons
// on it without plates, those that belong together close (ChipGroup). The workspaces stand in the middle
// of the screen, the two groups at the ends of the deep part, which grows where they need more. Its
// panels grow out of its lower edge (Hang). Everything in it is a button that answers the pointer.
// Left: search, the clock (a click shows the month under it), CPU and memory (the system
// monitor). While the clock of the desktop is in view (no window on the workspace), the bar leaves
// the time to it and keeps only the symbol of the calendar. What is playing is in the dock.
// Middle: the workspaces of Hyprland. Right: the network, Bluetooth, the volume (scrolling turns
// it), the battery when there is one, the bell with its count and power. Network, Bluetooth,
// volume, battery and power drop a quick panel under their symbol (WifiPanel, BluetoothPanel,
// SoundPanel, PowerPanel, SessionPanel) with what is needed most and the way to Settings; so does
// the phone, once one is paired (PhonePanel, its battery beside the symbol). Which
// one is open, and what folds it back, is in Popups.
// Super Shift Space hides it, and the frame goes on there as at the other sides (ipc: bar toggle,
// bar open <panel>, bar close).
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

    // A screen recording of this session runs: the bar shows a camera and the time, in the accent, which stop it. While it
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
            // The windows keep the same distance from the bar as from the frame, whose depth is part of
            // the gap they have to every side (gaps_out in hyprland.lua)
            exclusiveZone: Theme.barHeight - deep.foot
            color: "transparent"

            /// A button of the bar, with its name under it for whoever does not know the symbol. What it
            /// says may get longer or shorter: it grows with the bar and shows no more than has room
            component NamedChip: Chip {
                id: chip
                property string name
                plate: false
                Behavior on implicitWidth { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Component.onCompleted: contentItem.clip = true
                Hint { of: chip; text: chip.name }
            }

            /// A share in percent, with room for two digits: the bar would grow and shrink with every step
            component Figure: Label {
                id: figure
                property real share: 0
                textStyle: "value"
                text: Math.round(share * 100) + "%"
                horizontalAlignment: Text.AlignRight
                width: Math.max(implicitWidth, Math.ceil(room.advanceWidth))
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                Behavior on color { ColorAnimation { duration: Theme.durFast } }
                TextMetrics { id: room; font: figure.font; text: "00%" }
            }

            // Everything that is seen, on one stage: a press runs across the bar (StrixUI, motion.md).
            // The keys the bar gets while something hangs from it go to Popups from here, whichever
            // button has the focus
            Stage {
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => Popups.key(event)

                // Beside the bar is the picture: a press there folds back what is open
                MouseArea {
                    anchors.fill: parent
                    onPressed: Popups.close()
                }

                // The frame, as at the other sides of the screen. Where the bar needs all of a small one it is longer
                Frame { side: Edges.Top; least: deep.goal + deep.runs }
                EdgeForm {
                    id: deep
                    side: Edges.Top
                    foot: deep.frame
                    // The curve is long where there is room for it, and gives way to the buttons where not
                    readonly property real most: Math.max(leftRow.implicitWidth, rightRow.implicitWidth)
                    readonly property real curve: Math.max(shortest, Math.min(160, bar.width / 12, half + shortest - most))
                    readonly property real shortest: Theme.space6
                    runs: curve
                    Behavior on runs { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    y: foot
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: along
                    height: Theme.barHeight - foot

                    // Both groups have half of what the workspaces leave free, and the panels that hang from
                    // their ends room for the curve beside them
                    readonly property real aside: curve / 2 + Theme.space4
                    readonly property real half: (bar.width - workspaces.implicitWidth) / 2 - shortest - Theme.space4 - Theme.space3
                    readonly property real needs: workspaces.implicitWidth + 2 * (Math.min(half, most) + Theme.space3 + aside)
                    /// How long it is once it has grown. An even length, so what is in its middle is in the
                    /// middle of the screen, on whole pixels
                    readonly property real goal: 2 * Math.ceil(Math.max(needs, 0.42 * bar.width) / 2)
                    property real along: goal
                    Behavior on along { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                }

                // What stands in it, in the middle of the whole depth
                Item {
                    id: inner
                    anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
                    width: deep.width - 2 * deep.aside
                    height: Theme.barHeight

                    // Those that belong together stand close (ChipGroup)
                    Row {
                        id: leftRow
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        spacing: Theme.space1

                        ChipGroup {
                            id: leftGroup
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
                            }
                            // CPU and memory are one button: the system monitor (btop, strix-monitor)
                            NamedChip {
                                id: load
                                name: "System monitor"
                                onClicked: { Popups.close(); Quickshell.execDetached(["strix-monitor"]) }
                                Icon { name: "cpu"; color: load.symbolInk; hovered: load.hovered; anchors.verticalCenter: parent.verticalCenter }
                                Figure { share: root.cpu }
                                Icon { name: "memory-stick"; color: load.symbolInk; hovered: load.hovered; anchors.verticalCenter: parent.verticalCenter }
                                Figure { share: root.memory }
                            }
                        }
                    }

                    // The workspaces from the first one on
                    Workspaces {
                        id: workspaces
                        // On a very small screen with everything in it they make room for the right row
                        x: Math.min((parent.width - width) / 2, parent.width - rightRow.width - Theme.space2 - width)
                        anchors.verticalCenter: parent.verticalCenter
                        count: Math.max(5, ...Hyprland.workspaces.values.map(w => w.id))
                        current: (Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1) - 1
                        used: Hyprland.workspaces.values.filter(w => w.id > 0).map(w => w.id - 1)
                        onActivated: index => Hyprland.dispatch("hl.dsp.focus({ workspace = " + (index + 1) + " })")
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

                    Row {
                        id: rightRow
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: Theme.space1

                        // The state of the machine
                        ChipGroup {
                            id: stateGroup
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
                                // A long name is cut, sooner on a small screen, where the bar is to stay in the
                                // middle. Where the other marks leave no room for it, it goes
                                readonly property int most: Math.min(bar.width < 1600 ? 12 : 20, Math.floor(spare / letter.averageCharacterWidth))
                                readonly property real spare: {
                                    let wide = Theme.icon + 3 * Theme.space2 + Theme.space1 + wayGroup.implicitWidth
                                    for (const chip of net.parent.children) if (chip !== net && chip.visible) wide += chip.implicitWidth
                                    return deep.half - wide
                                }
                                FontMetrics { id: letter; font.family: Theme.styles.value.family; font.pixelSize: Theme.styles.value.pixelSize; font.weight: Theme.styles.value.weight }
                                text: root.network.length <= most ? root.network : most > 5 ? root.network.slice(0, most - 1) + "…" : ""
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
                                Label { visible: PhoneLink.inbox.unread > 0; anchors.verticalCenter: parent.verticalCenter; text: PhoneLink.inbox.unread + " new"; textStyle: "value"; color: phone.ink }
                            }
                            NamedChip {
                                id: vol
                                name: "Sound"
                                iconName: root.volumeIcon
                                faint: root.muted
                                open: bar.dropHere === "sound"
                                onClicked: Popups.toggle("sound", bar.modelData.name)
                                Figure { visible: !root.muted; share: root.volume; color: vol.ink }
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
                            // While a recording runs: a camera and the time in the accent; a click stops it. Nothing
                            // here moves but the seconds: it is on every picture that is recorded
                            NamedChip {
                                id: rec
                                name: "Stop the recording"
                                visible: root.recording
                                iconName: "video"
                                live: true
                                onClicked: { Popups.close(); Quickshell.execDetached(["strix-capture", "stop"]) }
                                Label {
                                    id: since
                                    textStyle: "value"
                                    // One width for the time and for Stop, so the bar beside it stands still
                                    TextMetrics { id: widest; font: since.font; text: "00:00" }
                                    width: Math.max(Math.ceil(widest.advanceWidth), implicitWidth)
                                    color: rec.ink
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
                                live: true
                                onClicked: Popups.toggle("sound", bar.modelData.name)
                            }
                        }
                        // The tray, staying awake, the messages and the way out
                        ChipGroup {
                            id: wayGroup
                            Tray {
                                id: tray
                                plate: false
                                window: bar
                                place: bar.hangRight(wayGroup.x + tray.x + tray.width, tray.wide)
                                screenName: bar.modelData.name
                            }
                            NamedChip {
                                name: root.awake ? "Let the desktop rest again" : "Stay awake"
                                // A theme without drawings keeps the cup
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
            }

            /// The clock of the desktop shows the time and the date on this screen: it is switched on
            /// and no window stands on the workspace (as DesktopClock.bare)
            readonly property bool clockOnDesktop: {
                if (!Desktop.clock) return false
                const monitor = Hyprland.monitorFor(bar.modelData)
                const workspace = monitor ? monitor.activeWorkspace : null
                return !workspace || workspace.toplevels.values.length === 0
            }

            /// Where on the screen a panel hangs: `hangLeft` for one that begins with the bar's first button,
            /// `hangRight` for one that is `wide` and ends where a button does that ends at `end` in the
            /// right row. Not where the bar stands while it still grows, but where it will
            readonly property real hangLeft: Math.round((bar.width - deep.goal) / 2 + deep.aside)
            function hangRight(end, wide) { return Math.round((bar.width + deep.goal) / 2 - deep.aside - rightRow.width + end - wide) }

            // The calendar under the clock, folded back like a quick panel
            readonly property bool calendarHere: Popups.shows("calendar", bar.modelData.name)
            PopupWindow {
                id: calendarWindow
                visible: root.shown && calendarPresence.present
                anchor.window: bar
                // The month grows out of the bar at its left end, under the clock. The window is larger
                // than it, as that of the quick panels below: room for the curves beside it
                anchor.adjustment: PopupAdjustment.None
                readonly property real left: Math.min(Theme.space6, bar.hangLeft)
                anchor.rect.x: bar.hangLeft - left
                anchor.rect.y: bar.height - ground.foot
                implicitWidth: left + monthPlate.width + Theme.space6
                implicitHeight: ground.foot + monthPlate.height
                mask: Region { x: calendarWindow.left; y: ground.foot; width: monthPlate.width; height: monthPlate.height }
                color: "transparent"

                Presence { id: calendarPresence; open: bar.calendarHere }
                // The month is cut in from the clock that opened it
                Connections {
                    target: calendarPresence
                    function onOpenChanged() {
                        if (calendarPresence.open) monthPlate.engrave(clockButton.width / 2, 0)
                    }
                }

                Surface {
                    id: monthPlate
                    x: calendarWindow.left
                    y: ground.foot
                    stage: true
                    width: month.width + 2 * Theme.space3
                    height: month.height + 2 * Theme.space3
                    elevation: "none"
                    Hang { id: ground; from: calendarWindow; radius: monthPlate.radius; slide: Theme.space2 * (1 - calendarPresence.shown) }
                    // The month stands one step and a half inside, its arrows near the corner
                    inset: Theme.space3
                    opacity: calendarPresence.shown
                    transform: Translate { y: -Theme.space2 * (1 - calendarPresence.shown) }
                    focus: true
                    Keys.onPressed: event => Popups.key(event)
                    WayOut {
                        name: "calendar"
                        open: bar.calendarHere
                        windows: [bar, calendarWindow]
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
                    dropCut.play(dropWindow.body.width - dropWindow.source.width / 2, 0)
                }
            }

            // The messages are a window of their own (Notifications). While the bell has them
            // open, a click on the bar is none beside them
            readonly property bool messagesHere: Popups.shows("notifications", bar.modelData.name)
            Binding {
                target: root.messages
                property: "beside"
                value: [bar]
                when: bar.messagesHere
            }

            PopupWindow {
                id: dropWindow
                readonly property Item source: ({ update: upd, wifi: net, bluetooth: bt, phone: phone, sound: vol, power: bat, session: powerButton })[bar.dropShowing] || powerButton
                readonly property Item body: ({ update: updateDrop, wifi: wifiDrop, bluetooth: btDrop, phone: phoneDrop, sound: soundDrop, power: powerDrop, session: sessionDrop })[bar.dropShowing] || sessionDrop

                /// The buttons of the bar its own is one of: the panel hangs under them
                readonly property Item group: bar.dropShowing === "session" ? wayGroup : stateGroup

                visible: root.shown && dropPresence.present
                anchor.window: bar
                readonly property real plateWidth: Math.max(body.implicitWidth, group.width)
                readonly property real place: bar.hangRight(group.x + group.width, plateWidth)
                /// The room around it for the curves beside it, as far as the screen goes. Only the panel
                /// takes the pointer, so a click beside it reaches what is there and folds it back. It
                /// stands where it is told: a window close to the edge would be pushed away from it
                anchor.adjustment: PopupAdjustment.None
                readonly property real left: Math.min(Theme.space6, place)
                readonly property real right: Math.min(Theme.space6, bar.width - place - plateWidth)
                /// It begins over the lower edge of the bar, whose light it covers (Hang)
                readonly property real foot: Theme.lineBold
                anchor.rect.x: place - left
                anchor.rect.y: bar.height - foot
                implicitWidth: left + plateWidth + right
                implicitHeight: foot + body.height
                mask: Region { x: dropWindow.left; y: dropWindow.foot; width: dropWindow.plateWidth; height: dropWindow.body.height }
                color: "transparent"
                readonly property real slide: Theme.space2 * (1 - dropPresence.shown)

                Presence { id: dropPresence; open: bar.dropHere !== "" }

                Stage {
                    id: dropStage
                    x: dropWindow.left
                    y: dropWindow.foot
                    width: dropWindow.plateWidth
                    height: dropWindow.body.height
                    opacity: dropPresence.shown
                    focus: true
                    Keys.onPressed: event => Popups.key(event)
                    WayOut {
                        name: bar.dropHere
                        names: root.drops.filter(n => n !== "update" || root.updateReady)
                        open: bar.dropHere !== ""
                        windows: [bar, dropWindow]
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
                        y: -dropWindow.slide
                    }
                    layer.enabled: dropCut.running
                    layer.effect: dropCut.effect
                    Engrave { id: dropCut; hold: Theme.durFast }
                    Turn { id: dropTurn; target: dropStage; apply: false }

                    UpdatePanel {
                        id: updateDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "update"
                        update: root.update
                        onDone: Popups.close()
                    }
                    WifiPanel {
                        id: wifiDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "wifi"
                        active: bar.dropHere === "wifi"
                        onSettings: page => root.settings(page)
                    }
                    BluetoothPanel {
                        id: btDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "bluetooth"
                        active: bar.dropHere === "bluetooth"
                        onSettings: page => root.settings(page)
                    }
                    PhonePanel {
                        id: phoneDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "phone"
                        onSettings: page => root.settings(page)
                    }
                    SoundPanel {
                        id: soundDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "sound"
                        onSettings: page => root.settings(page)
                    }
                    PowerPanel {
                        id: powerDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "power"
                        active: bar.dropHere === "power"
                        awake: root.awake
                        onStayAwake: on => root.stayAwake(on)
                        onSettings: page => root.settings(page)
                    }
                    SessionPanel {
                        id: sessionDrop
                        width: dropStage.width
                        under: dropWindow
                        visible: bar.dropShowing === "session"
                        onDone: Popups.close()
                        onSettings: page => root.settings(page)
                    }
                }
            }
        }
    }
}
