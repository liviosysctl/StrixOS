// Bluetooth in a quick panel: the switch, the paired devices (a click connects or disconnects,
// with the battery of those that tell it), and pairing a new one right here: "Add a device"
// searches while the panel is open, and a click on what it finds pairs and trusts it. The way to
// Settings › Bluetooth stays below.
import QtQuick
import Quickshell.Bluetooth
import Strix

QuickPanel {
    id: root

    /// Searches only while it is shown
    property bool active: false
    onActiveChanged: if (!active && root.searching) root.adapter.discovering = false

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: !!(root.adapter && root.adapter.enabled)
    readonly property bool searching: !!(root.adapter && root.adapter.discovering)
    readonly property var devices: root.adapter
        ? root.adapter.devices.values.filter(d => d.paired).sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name)).slice(0, 6)
        : []
    // Found while searching; a device without a name is not one to pick
    readonly property var found: root.adapter && root.searching
        ? root.adapter.devices.values.filter(d => !d.paired && d.name).slice(0, 6)
        : []

    /// The devices that are connected
    readonly property var linked: root.devices.filter(d => d.connected)
    reading: root.adapter === null ? "None" : !root.on ? "Off" : root.linked.length === 1 ? root.linked[0].name : root.linked.length > 1 ? String(root.linked.length) : "On"
    unit: root.on && root.linked.length > 1 ? "devices" : ""
    caption: "Bluetooth"
    aside: Switch {
        look: "bar"
        visible: root.adapter !== null
        checked: root.on
        Accessible.name: "Bluetooth"
        onToggled: { Sounds.switched(checked); root.adapter.enabled = checked }
    }

    // The search ends before the panel folds back
    StepBack { when: root.active && root.searching; onTaken: root.adapter.discovering = false }

    QuickHint {
        visible: root.on && root.devices.length === 0 && !root.searching
        text: "No paired devices"
    }
    Repeater {
        model: root.on ? root.devices : []
        ListRow {
            required property var modelData
            width: parent.width
            iconName: "bluetooth"
            busy: modelData.state === BluetoothDeviceState.Connecting || modelData.state === BluetoothDeviceState.Disconnecting
            text: modelData.name || modelData.address
            selected: modelData.connected
            detail: !modelData.connected ? ""
                : modelData.batteryAvailable ? Math.round(modelData.battery * (modelData.battery > 1 ? 1 : 100)) + "%" : "Connected"
            onClicked: modelData.connected ? modelData.disconnect() : modelData.connect()
        }
    }

    ListRow {
        visible: root.on
        width: parent.width
        iconName: root.searching ? "x" : "plus"
        text: root.searching ? "Stop searching" : "Add a device"
        onClicked: root.adapter.discovering = !root.searching
    }
    // As long as it searches, also under what it has found already
    Item {
        visible: root.searching
        width: parent.width
        height: Theme.control
        WaitCells { x: Theme.space2; width: Theme.icon; running: parent.visible; anchors.verticalCenter: parent.verticalCenter }
        QuickHint { x: Theme.space2 + Theme.icon + Theme.space2; width: parent.width - x - Theme.space2; text: "Put the device into pairing mode." }
    }
    Repeater {
        model: root.found
        ListRow {
            required property var modelData
            width: parent.width
            iconName: "bluetooth"
            busy: modelData.pairing
            text: modelData.name
            detail: modelData.pairing ? "Pairing" : "New"
            onClicked: {
                if (modelData.pairing) return
                modelData.trusted = true
                modelData.pair()
            }
        }
    }
    ListRow { width: parent.width; iconName: "settings"; text: "Bluetooth settings"; onClicked: root.settings("bluetooth") }
}
