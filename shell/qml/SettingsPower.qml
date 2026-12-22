// Settings › Power: the battery and its charge limit (strix-battery, through UPower, where the
// firmware has one), the power profile (power-profiles-daemon), when the screen dims, locks and goes
// off and the machine sleeps (strix-idle, on power and on battery), the apps of the last session
// after logging in (strix-session, Desktop.restore), what closing the lid does (strix.desktop.lid in
// machine.nix), suspend and hibernate.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Strix

SettingsPage {
    id: page

    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: !!(page.battery && page.battery.ready && page.battery.isLaptopBattery)
    readonly property real charge: page.hasBattery ? (page.battery.percentage > 1 ? page.battery.percentage / 100 : page.battery.percentage) : 0
    readonly property string told: {
        if (!page.hasBattery) return ""
        const s = page.battery.state
        const full = page.duration(page.battery.timeToFull)
        if (s === UPowerDeviceState.Charging) return full !== "" ? "Charging, full in " + full : "Charging"
        if (s === UPowerDeviceState.FullyCharged) return "Full"
        const left = page.duration(page.battery.timeToEmpty)
        return left !== "" ? left + " left" : "On battery"
    }
    status: page.hasBattery ? Math.round(page.charge * 100) + "%. " + page.told : ["Saver", "Balanced", "Performance"][[PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance].indexOf(PowerProfiles.profile)] + " profile"

    function duration(seconds) {
        if (!seconds) return ""
        const h = Math.floor(seconds / 3600)
        const m = Math.round((seconds % 3600) / 60)
        return h > 0 ? h + " h " + m + " min" : m + " min"
    }

    property string lid: "suspend"
    FileView { path: "/etc/xdg/strix/lid"; printErrors: false; onLoaded: page.lid = text().trim() }

    // ------------------------------------------------ the times: seconds, 0 for never
    property var idle: ({ ac: {}, battery: {} })
    /// The set that is shown: "ac" or "battery"
    property string source: "ac"
    readonly property var times: page.idle[page.source] || ({})
    readonly property var actions: [
        { action: "dim", word: "Dim", title: "Dim the screen", steps: [0, 60, 120, 240, 600] },
        { action: "lock", word: "Lock", title: "Lock the screen", steps: [0, 120, 300, 600, 1800] },
        { action: "off", word: "Off", title: "Turn the screen off", steps: [0, 300, 600, 900, 1800] },
        { action: "sleep", word: "Sleep", title: "Go to sleep", steps: [0, 900, 1800, 3600, 7200] }
    ]
    function label(seconds) {
        if (seconds === 0) return "Never"
        const n = Number((seconds < 60 ? seconds : seconds < 3600 ? seconds / 60 : seconds / 3600).toFixed(1))
        return "After " + n + (seconds < 60 ? " second" : seconds < 3600 ? " minute" : " hour") + (n === 1 ? "" : "s")
    }
    function setIdle(action, seconds) {
        const next = JSON.parse(JSON.stringify(page.idle))
        next[page.source][action] = seconds
        page.idle = next
        Quickshell.execDetached(["strix-idle", "set", page.source, action, String(seconds)])
    }
    Process {
        id: readIdle
        command: ["strix-idle", "show"]
        stdout: StdioCollector { onStreamFinished: { try { page.idle = JSON.parse(text) } catch (e) {} } }
    }

    // ------------------------------------------------ the charge limit: { supported, on, start, end }
    property var limit: ({ supported: false })
    Process {
        id: limitCommand
        stdout: StdioCollector { onStreamFinished: { try { page.limit = JSON.parse(text) } catch (e) {} } }
    }
    function runLimit(words) {
        limitCommand.command = ["strix-battery", "limit"].concat(words)
        limitCommand.running = true
    }

    onActiveChanged: if (active) { readIdle.running = true; page.runLimit([]) }

    SettingsGroup {
        title: "Energy"
        SettingsRow {
            visible: page.hasBattery
            row: "battery"
            title: "Battery"
            text: page.told
            Charge { width: 64; height: 28; value: page.charge; charging: page.hasBattery && page.battery.state === UPowerDeviceState.Charging }
        }
        SettingsSwitch {
            visible: page.hasBattery && page.limit.supported === true
            row: "limit"
            title: "Charge limit"
            text: "Stops at " + (page.limit.end || 80) + "%, so a battery that is always plugged in lasts years longer"
            checked: page.limit.on === true
            onToggled: on => page.runLimit([on ? "on" : "off"])
        }
        SettingsProfile {}
    }

    SettingsGroup {
        title: "When nobody is here"
        aside: SettingsSegments {
            visible: page.hasBattery
            model: ["Plugged in", "On battery"]
            currentIndex: page.source === "battery" ? 1 : 0
            onActivated: index => page.source = index === 1 ? "battery" : "ac"
        }
        SettingsLine { width: parent.width; steps: page.actions.map(a => ({ word: a.word, seconds: page.times[a.action] || 0 })) }
        Repeater {
            model: page.actions
            SettingsRow {
                id: one
                required property var modelData
                // A time that was set elsewhere stands among the usual ones
                readonly property int now: page.times[modelData.action] || 0
                readonly property var steps: modelData.steps.indexOf(now) >= 0 ? modelData.steps : modelData.steps.concat([now]).sort((a, b) => a - b)
                row: modelData.action
                title: modelData.title
                SettingsChoice {
                    least: 160
                    model: one.steps.map(s => page.label(s))
                    currentIndex: one.steps.indexOf(one.now)
                    onActivated: index => page.setIdle(one.modelData.action, one.steps[index])
                }
            }
        }
    }

    SettingsGroup {
        title: "Closing and starting"
        SettingsSwitch {
            row: "restore"
            title: "Open the last apps again"
            text: "After the login, each on its desktop"
            checked: Desktop.restore
            onToggled: on => Desktop.set("restore", on)
        }
        SettingsRow {
            row: "lid"
            title: "Closing the lid"
            text: "Set by strix.desktop.lid in /etc/nixos/machine.nix"
            Label {
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.textMuted
                text: ({ suspend: "Suspends", hibernate: "Hibernates", lock: "Locks", ignore: "Does nothing" })[page.lid] || page.lid
            }
        }
        SettingsRow {
            row: "sleep-now"
            title: "Sleep now"
            text: "Hibernate uses no power, and takes longer to come back"
            Button { text: "Suspend"; onClicked: Quickshell.execDetached(["systemctl", "suspend"]) }
            Button { text: "Hibernate"; onClicked: Quickshell.execDetached(["systemctl", "hibernate"]) }
        }
    }
}
