// The top bar (TopBar in StrixUI): no band of its own, its buttons on the wallpaper, those that
// belong together on one plate of smoked glass (ChipGroup). None needs a hint.
// Left: search, the clock (a click shows the month under it), CPU and memory (the system
// monitor), then what is playing (a click on the title opens the media player under it).
// Middle: the workspaces of Hyprland. Right: the network, Bluetooth, the volume (scrolling turns
// it, the middle button mutes) and the battery when there is one, each opening its quick panel
// under it (Wi-Fi, Bluetooth, sound, power), the bell with its count and power, which opens the
// panel of the session. Which panel is open is in Popups; one opening closes the calendar and the
// player, and the other way round. Super Shift Space hides it (ipc: bar toggle).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import Strix

Scope {
    id: root

    property bool shown: true

    IpcHandler {
        target: "bar"
        function toggle(): void { root.shown = !root.shown }
    }

    /// The quick panel open, "" when none is
    readonly property string drop: ["wifi", "bluetooth", "sound", "power", "session"].indexOf(Popups.current) >= 0 ? Popups.current : ""
    onShownChanged: if (!shown) Popups.close()
    // One thing hangs from the bar at a time: a quick panel, the month or the player
    Connections {
        target: Popups
        function onCurrentChanged() {
            if (Popups.current === "") return
            root.calendarOn = ""
            root.mediaOn = ""
        }
    }
    onCalendarOnChanged: if (calendarOn !== "") Popups.close()
    onMediaOnChanged: if (mediaOn !== "") Popups.close()

    // What is playing: the player that plays, else the last one that did, else the first
    property var lastPlayer: null
    readonly property var player: {
        const players = Mpris.players.values
        return players.find(p => p.isPlaying)
            || (players.includes(root.lastPlayer) ? root.lastPlayer : null)
            || players[0] || null
    }
    // The screen whose bar shows the media player, "" when it is closed
    property string mediaOn: ""
    // The screen whose bar shows the month, "" when it is closed
    property string calendarOn: ""

    /// A share as a figure of two places: a figure space in front of a single digit keeps the
    /// button as wide as it was
    function figure(share) {
        const percent = Math.round(share * 100)
        return (percent < 10 ? "\u2007" : "") + percent + "%"
    }
    /// A text cut to `most` signs, so one long name does not push the others out of the bar
    function short(text, most) {
        return text.length > most ? text.slice(0, most - 1) + "\u2026" : text
    }

    function settings(page) {
        Popups.close()
        Quickshell.execDetached(["strix-settings", page])
    }
    onPlayerChanged: {
        if (!root.player) root.mediaOn = ""
        else if (root.player.isPlaying) root.lastPlayer = root.player
    }
    // MPRIS sends the position only on a seek: ask for it every second while the player is open
    Timer {
        interval: 1000
        repeat: true
        running: root.mediaOn !== "" && !!root.player && root.player.isPlaying
        onTriggered: root.player.positionChanged()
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

    // The volume of the default output
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: root.sink ? [root.sink] : [] }
    readonly property real volume: root.sink && root.sink.audio ? root.sink.audio.volume : 0
    readonly property bool muted: !!(root.sink && root.sink.audio && root.sink.audio.muted)

    // Bluetooth: the button shows when there is an adapter, with the number of devices connected
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property int btConnected: root.adapter ? root.adapter.devices.values.filter(d => d.connected).length : 0

    // Staying awake (strix-idle awake): nothing dims, locks or sleeps by itself, until the logout
    property bool awake: false
    Process {
        id: readAwake
        command: ["strix-idle", "awake", "state"]
        running: true
        stdout: StdioCollector { onStreamFinished: root.awake = text.trim() === "on" }
    }
    function stayAwake(on) {
        root.awake = on
        Quickshell.execDetached(["strix-idle", "awake", on ? "on" : "off"])
    }

    // The battery, on a laptop
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: !!(root.battery && root.battery.ready && root.battery.isLaptopBattery)
    readonly property real charge: root.hasBattery ? (root.battery.percentage > 1 ? root.battery.percentage / 100 : root.battery.percentage) : 0
    readonly property bool charging: root.hasBattery && (root.battery.state === UPowerDeviceState.Charging
        || root.battery.state === UPowerDeviceState.FullyCharged || root.battery.state === UPowerDeviceState.PendingCharge)

    // CPU from /proc/stat, memory from /proc/meminfo, every two seconds
    property real cpu: 0
    property real memory: 0
    property var lastCpu: null

    FileView { id: stat; path: "/proc/stat" }
    FileView { id: meminfo; path: "/proc/meminfo" }
    Timer {
        interval: 2000
        running: root.shown
        repeat: true
        triggeredOnStart: true
        onTriggered: {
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
            anchors { top: true; left: true; right: true }
            implicitHeight: Theme.barHeight
            exclusiveZone: Theme.barHeight
            color: "transparent"

            // Everything that is seen, on one stage: a press runs across the bar (StrixUI,
            // motion.md)
            Stage {
                anchors.fill: parent
                // The keys the bar gets while a quick panel hangs from it go to Popups
                focus: true
                Keys.onPressed: event => Popups.key(event)

                // Every part of the bar is a button on smoked glass, as high as every control, two steps
                // from the edge of the screen. Buttons that belong together share one plate, parted by
                // hair lines (ChipGroup): fewer plates, and every plate draws a shadow
                Row {
                    anchors { left: parent.left; leftMargin: Theme.space2; bottom: parent.bottom }
                    spacing: Theme.space1

                    ChipGroup {
                        Chip {
                            plate: false
                            iconName: "search"
                            onClicked: Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "search", "toggle"])
                        }
                        Chip {
                            id: clockButton
                            plate: false
                            open: bar.calendarHere
                            text: Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
                            onClicked: root.calendarOn = bar.calendarHere ? "" : bar.modelData.name
                        }
                        // CPU and memory are one button: the system monitor (btop, strix-monitor)
                        Chip {
                            id: load
                            plate: false
                            onClicked: Quickshell.execDetached(["strix-monitor"])
                            Icon { name: "cpu"; color: load.symbolInk; hovered: load.hovered; anchors.verticalCenter: parent.verticalCenter }
                            Label { textStyle: "value"; text: root.figure(root.cpu); anchors.verticalCenter: parent.verticalCenter }
                            Icon { name: "memory-stick"; color: load.symbolInk; hovered: load.hovered; anchors.verticalCenter: parent.verticalCenter }
                            Label { textStyle: "value"; text: root.figure(root.memory); anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    // What is playing: the symbol pauses and plays, the title opens the player
                    ChipGroup {
                        visible: !!root.player
                        Chip {
                            plate: false
                            iconName: root.player && root.player.isPlaying ? "pause" : "play"
                            enabled: !!root.player && root.player.canTogglePlaying
                            onClicked: root.player.togglePlaying()
                        }
                        Chip {
                            id: playing
                            plate: false
                            open: bar.mediaHere
                            text: root.short(!root.player ? "" : [root.player.trackTitle, root.player.trackArtist].filter(t => t).join("  ") || root.player.identity, 36)
                            onClicked: root.mediaOn = bar.mediaHere ? "" : bar.modelData.name
                        }
                    }
                }

                Workspaces {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                    count: Math.max(5, ...Hyprland.workspaces.values.map(w => w.id > 0 ? w.id : 0))
                    current: (Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1) - 1
                    used: Hyprland.workspaces.values.filter(w => w.id > 0).map(w => w.id - 1)
                    onActivated: index => Hyprland.dispatch("hl.dsp.focus({ workspace = " + (index + 1) + " })")
                }

                Row {
                    anchors { right: parent.right; rightMargin: Theme.space2; bottom: parent.bottom }
                    spacing: Theme.space1

                    // The state of the machine
                    ChipGroup {
                        Chip {
                            id: net
                            plate: false
                            iconName: "wifi"
                            text: root.short(root.network, 20)
                            faint: root.network === "Offline"
                            open: bar.dropHere === "wifi"
                            onClicked: Popups.toggle("wifi", bar.modelData.name)
                        }
                        Chip {
                            id: bt
                            plate: false
                            visible: root.adapter !== null
                            iconName: "bluetooth"
                            text: root.btConnected > 0 ? String(root.btConnected) : ""
                            faint: !(root.adapter && root.adapter.enabled)
                            open: bar.dropHere === "bluetooth"
                            onClicked: Popups.toggle("bluetooth", bar.modelData.name)
                        }
                        Chip {
                            id: vol
                            plate: false
                            iconName: root.muted ? "volume-x" : "volume-2"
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
                        Chip {
                            id: bat
                            plate: false
                            visible: root.hasBattery
                            iconName: root.charging ? "battery-charging" : "battery-medium"
                            text: Math.round(root.charge * 100) + "%"
                            open: bar.dropHere === "power"
                            onClicked: Popups.toggle("power", bar.modelData.name)
                        }
                    }
                    // The messages and the way out
                    ChipGroup {
                        Chip {
                            plate: false
                            iconName: "bell"
                            text: Notifs.count > 0 ? String(Notifs.count) : ""
                            onClicked: Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "notifications", "toggle"])
                        }
                        Chip {
                            id: powerButton
                            plate: false
                            iconName: "power"
                            open: bar.dropHere === "session"
                            onClicked: Popups.toggle("session", bar.modelData.name)
                        }
                    }
                }
            }

            // The media player under the title, folded back by a click anywhere else
            readonly property bool mediaHere: !!root.player && root.mediaOn === bar.modelData.name
            HyprlandFocusGrab {
                windows: [bar, mediaWindow]
                active: bar.mediaHere
                onCleared: if (bar.mediaHere) root.mediaOn = ""
            }
            PopupWindow {
                id: mediaWindow
                visible: root.shown && bar.mediaHere
                anchor.window: bar
                anchor.rect.x: playing.mapToItem(null, 0, 0).x
                anchor.rect.y: bar.height
                implicitWidth: media.implicitWidth
                implicitHeight: media.implicitHeight + Theme.space2
                color: "transparent"

                MediaPlayer {
                    id: media
                    y: Theme.space2
                    stage: true
                    // It is cut in from the title that opened it, like an engraving
                    Connections {
                        target: bar
                        function onMediaHereChanged() { if (bar.mediaHere) media.engrave(playing.width / 2, 0) }
                    }
                    title: root.player ? root.player.trackTitle : ""
                    artist: root.player ? root.player.trackArtist : ""
                    cover: root.player ? root.player.trackArtUrl : ""
                    playing: !!root.player && root.player.isPlaying
                    position: root.player && root.player.positionSupported ? root.player.position : 0
                    length: root.player && root.player.lengthSupported ? root.player.length : 0
                    onPrevious: if (root.player.canGoPrevious) root.player.previous()
                    onToggle: if (root.player.canTogglePlaying) root.player.togglePlaying()
                    onNext: if (root.player.canGoNext) root.player.next()
                }
            }

            // The calendar under the clock, folded back the same way
            readonly property bool calendarHere: root.calendarOn === bar.modelData.name
            HyprlandFocusGrab {
                windows: [bar, calendarWindow]
                active: bar.calendarHere
                onCleared: if (bar.calendarHere) root.calendarOn = ""
            }
            PopupWindow {
                id: calendarWindow
                visible: root.shown && bar.calendarHere
                anchor.window: bar
                anchor.rect.x: clockButton.mapToItem(null, 0, 0).x
                anchor.rect.y: bar.height
                implicitWidth: month.width + 2 * Theme.space3
                implicitHeight: month.height + 2 * Theme.space3 + Theme.space2
                color: "transparent"

                Surface {
                    id: monthPlate
                    y: Theme.space2
                    stage: true
                    // The month is cut in from the clock that opened it
                    Connections {
                        target: bar
                        function onCalendarHereChanged() { if (bar.calendarHere) monthPlate.engrave(clockButton.width / 2, 0) }
                    }
                    width: parent.width
                    height: parent.height - Theme.space2
                    elevation: "panel"
                    // The month stands one step and a half inside, its arrows near the corner
                    inset: Theme.space3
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

            HyprlandFocusGrab {
                windows: [bar, dropWindow]
                active: bar.dropHere !== ""
                onCleared: if (bar.dropHere !== "") Popups.close()
            }

            PopupWindow {
                id: dropWindow
                readonly property Item source: ({ wifi: net, bluetooth: bt, sound: vol, power: bat, session: powerButton })[bar.dropShowing] || powerButton
                readonly property Item body: ({ wifi: wifiDrop, bluetooth: btDrop, sound: soundDrop, power: powerDrop, session: sessionDrop })[bar.dropShowing] || sessionDrop

                visible: root.shown && dropPresence.present
                // Under its button, its right edge at the button's right edge, inside the screen
                anchor.window: bar
                anchor.rect.x: Math.max(Theme.space2, Math.min(bar.width - width - Theme.space2,
                    source.mapToItem(null, source.width, 0).x - width))
                anchor.rect.y: bar.height
                implicitWidth: body.width
                implicitHeight: body.height + Theme.space2
                color: "transparent"

                Presence { id: dropPresence; open: bar.dropHere !== "" }

                Stage {
                    id: dropStage
                    anchors.fill: parent
                    opacity: dropPresence.shown
                    focus: true
                    Keys.onPressed: event => Popups.key(event)
                    transform: [dropTurn.scaling, dropShift]
                    Translate {
                        id: dropShift
                        y: -Theme.space2 * (1 - dropPresence.shown)
                    }
                    layer.enabled: dropCut.running
                    layer.effect: dropCut.effect
                    Engrave { id: dropCut; hold: Theme.durFast }
                    Turn { id: dropTurn; target: dropStage; apply: false }

                    WifiPanel {
                        id: wifiDrop
                        y: Theme.space2
                        visible: bar.dropShowing === "wifi"
                        active: bar.dropHere === "wifi"
                        onSettings: page => root.settings(page)
                    }
                    BluetoothPanel {
                        id: btDrop
                        y: Theme.space2
                        visible: bar.dropShowing === "bluetooth"
                        onSettings: page => root.settings(page)
                    }
                    SoundPanel {
                        id: soundDrop
                        y: Theme.space2
                        visible: bar.dropShowing === "sound"
                        onSettings: page => root.settings(page)
                    }
                    PowerPanel {
                        id: powerDrop
                        y: Theme.space2
                        visible: bar.dropShowing === "power"
                        active: bar.dropHere === "power"
                        awake: root.awake
                        onStayAwake: on => root.stayAwake(on)
                        onSettings: page => root.settings(page)
                    }
                    SessionPanel {
                        id: sessionDrop
                        y: Theme.space2
                        visible: bar.dropShowing === "session"
                        onDone: Popups.close()
                    }
                }
            }
        }
    }
}
