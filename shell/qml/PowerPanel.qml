// Battery and brightness in a quick panel: the charge with the time left, the brightness of the
// screen (when it has a backlight), the power profile, the night light, staying awake and the way to
// Settings › Power.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Strix

QuickPanel {
    id: root

    /// Reads the brightness again while it is shown: the keys change it behind its back
    property bool active: false

    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: !!(root.battery && root.battery.ready && root.battery.isLaptopBattery)
    readonly property real charge: root.hasBattery ? (root.battery.percentage > 1 ? root.battery.percentage / 100 : root.battery.percentage) : 0
    readonly property var profiles: PowerProfiles.hasPerformanceProfile
        ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
        : [PowerProfile.PowerSaver, PowerProfile.Balanced]
    readonly property var names: ["Saver", "Balanced", "Performance"]

    function duration(seconds) {
        if (!seconds) return ""
        const h = Math.floor(seconds / 3600)
        const m = Math.round((seconds % 3600) / 60)
        return h > 0 ? h + " h " + m + " min" : m + " min"
    }

    // brightnessctl -m prints device,class,value,percent,max; nothing on a machine without backlight
    property bool hasBacklight: false
    property real brightness: 0
    Process {
        id: readLight
        command: ["brightnessctl", "-m", "-c", "backlight"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(",")
                root.hasBacklight = f.length >= 5 && Number(f[4]) > 0
                if (root.hasBacklight) root.brightness = Number(f[2]) / Number(f[4])
            }
        }
    }
    // The night light comes on by itself in the evening; here it is switched by hand
    property bool night: false
    Process {
        id: readNight
        command: ["strix-nightlight", "state"]
        stdout: StdioCollector { onStreamFinished: root.night = text.trim() === "on" }
    }
    // Stay awake: nothing dims, locks or sleeps by itself, until the logout. The bar keeps the
    // state, for its cup
    property bool awake: false
    signal stayAwake(bool on)
    onActiveChanged: if (active) { readLight.running = true; readNight.running = true }
    Component.onCompleted: { readLight.running = true; readNight.running = true }

    // With a battery: how full it is and how long that lasts; without one, the power profile
    reading: root.hasBattery ? String(Math.round(root.charge * 100)) : root.names[PowerProfiles.profile] || "Power"
    unit: root.hasBattery ? "%" : ""
    caption: {
        if (!root.hasBattery) return "Power"
        const s = root.battery.state
        if (s === UPowerDeviceState.Charging) return "Battery, full in " + root.duration(root.battery.timeToFull)
        if (s === UPowerDeviceState.FullyCharged) return "Battery, full, on power"
        if (s === UPowerDeviceState.PendingCharge) return "Battery, on power, not charging"
        const left = root.duration(root.battery.timeToEmpty)
        return left ? "Battery, " + left + " left" : "Battery"
    }

    Item {
        visible: root.hasBacklight
        width: parent.width
        height: Theme.control
        Slider {
            x: Theme.space2
            width: parent.width - 2 * Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            iconName: "sun"
            from: 0.05
            to: 1
            value: root.brightness
            onMoved: {
                root.brightness = value
                Quickshell.execDetached(["brightnessctl", "-q", "-c", "backlight", "-e4", "set", Math.round(value * 100) + "%"])
            }
        }
    }

    Item {
        width: parent.width
        height: Theme.control
        Segmented {
            x: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            model: root.profiles.map(p => root.names[p])
            currentIndex: Math.max(0, root.profiles.indexOf(PowerProfiles.profile))
            onActivated: index => PowerProfiles.profile = root.profiles[index]
        }
    }
    Item {
        width: parent.width
        height: Theme.control
        Switch {
            x: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            text: "Night light"
            checked: root.night
            onToggled: {
                Sounds.switched(checked)
                root.night = checked
                Quickshell.execDetached(["strix-nightlight", checked ? "on" : "off"])
            }
        }
    }
    Item {
        width: parent.width
        height: Theme.control
        Switch {
            x: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            text: "Stay awake"
            checked: root.awake
            onToggled: { Sounds.switched(checked); root.stayAwake(checked) }
        }
    }
    ListRow { width: parent.width; iconName: "settings"; text: "Power settings"; onClicked: root.settings("power") }
}
