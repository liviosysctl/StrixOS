// Says with a sound what comes and what goes (Sounds: connect, disconnect): the charger of a
// laptop, a Bluetooth device that carries sound, the network. Each is counted, and a count that
// has changed and then held for a moment is said once: a network that drops for a second and a
// headset that needs three tries say nothing. What is there when the shell starts is only noted.
// A mouse or a keyboard on Bluetooth is not counted: it falls asleep and wakes by itself all day.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.UPower

Scope {
    id: root

    readonly property var battery: UPower.displayDevice
    /// A laptop that does not run from its battery
    readonly property bool charger: !!(root.battery && root.battery.ready && root.battery.isLaptopBattery) && !UPower.onBattery
    readonly property var adapter: Bluetooth.defaultAdapter
    /// The connected devices that are not for the hand
    readonly property int heard: root.adapter
        ? root.adapter.devices.values.filter(d => d.connected && !String(d.icon).startsWith("input-")).length : 0
    /// As the bar has it: a Wi-Fi or a cable that is connected
    readonly property bool online: Networking.devices.values.some(d => (d.type === DeviceType.Wifi || d.type === DeviceType.Wired) && d.connected)

    /// How many of a kind are there. `interval` is how long a new count has to hold
    component Count: Timer {
        id: count
        property int now: 0
        /// What was said last; -1 until the first count has held
        property int said: -1
        running: true
        onNowChanged: restart()
        onTriggered: {
            if (count.said >= 0 && count.now !== count.said) Sounds.play(count.now > count.said ? "connect" : "disconnect")
            count.said = count.now
        }
    }

    Count { now: root.charger ? 1 : 0; interval: 600 }
    Count { now: root.heard; interval: 1500 }
    Count { now: root.online ? 1 : 0; interval: 3000 }
}
