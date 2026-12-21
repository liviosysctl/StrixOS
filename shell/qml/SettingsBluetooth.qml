// Settings › Bluetooth: on and off, the paired devices with their battery, and new ones while
// searching. BlueZ through Quickshell.Bluetooth.
import QtQuick
import Quickshell.Bluetooth
import Strix

SettingsPage {
    id: page

    /// The head of the page: whether it is on and what is connected
    readonly property var linked: page.adapter ? page.adapter.devices.values.filter(d => d.connected) : []
    readonly property string reading: !page.adapter ? "None" : !page.adapter.enabled ? "Off" : page.linked.length === 1 ? page.linked[0].name : page.linked.length > 1 ? String(page.linked.length) : "On"
    readonly property string unit: page.adapter && page.adapter.enabled && page.linked.length > 1 ? "devices" : ""
    readonly property string caption: "Bluetooth"

    property bool active: false

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var devices: page.adapter
        ? page.adapter.devices.values.slice().sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name))
        : []

    // Stop searching when the page goes away
    onActiveChanged: if (!active && page.adapter && page.adapter.discovering) page.adapter.discovering = false

    SettingGroup {
        title: "Bluetooth"
        SettingRow {
            width: parent.width
            title: "On"
            text: page.adapter === null ? "No Bluetooth on this machine"
                : !page.adapter.enabled ? "Turn it on to pair and connect devices" : ""
            Switch {
                enabled: page.adapter !== null
                checked: !!(page.adapter && page.adapter.enabled)
                onToggled: { Sounds.switched(checked); page.adapter.enabled = checked }
            }
        }
        SettingRow {
            visible: !!(page.adapter && page.adapter.enabled)
            width: parent.width
            title: "Find new devices"
            text: page.adapter && page.adapter.discovering ? "Searching; put the device into pairing mode" : ""
            Switch {
                checked: !!(page.adapter && page.adapter.discovering)
                onToggled: { Sounds.switched(checked); page.adapter.discovering = checked }
            }
        }
    }

    // The devices, while Bluetooth is on
    SettingGroup {
        title: "Devices"
        visible: !!(page.adapter && page.adapter.enabled)
        aside: Pager { id: devicePages; count: page.adapter && page.adapter.enabled ? page.devices.length : 0; per: 8 }
        Repeater {
            model: page.adapter && page.adapter.enabled ? page.devices.slice(devicePages.from, devicePages.to) : []
            SettingRow {
                required property var modelData
                visible: modelData.paired || page.adapter.discovering
                width: parent.width
                title: modelData.name || modelData.address
                text: (modelData.connected ? "Connected" : modelData.paired ? "Paired" : "New")
                    + (modelData.batteryAvailable ? " · battery " + Math.round(modelData.battery * (modelData.battery > 1 ? 1 : 100)) + "%" : "")
                Row {
                    spacing: Theme.space2
                    Button {
                        visible: !modelData.paired
                        variant: "primary"
                        loading: modelData.pairing
                        text: "Pair"
                        onClicked: { modelData.trusted = true; modelData.pair() }
                    }
                    Button {
                        visible: modelData.paired
                        text: modelData.connected ? "Disconnect" : "Connect"
                        onClicked: modelData.connected ? modelData.disconnect() : modelData.connect()
                    }
                    Button {
                        visible: modelData.paired
                        variant: "quiet"
                        text: "Forget"
                        onClicked: modelData.forget()
                    }
                }
            }
        }
        EmptyState {
            visible: !page.devices.some(d => d.paired) && !(page.adapter && page.adapter.discovering)
            width: parent.width
            title: "No device paired yet."
            text: "Put the device into pairing mode, then search for it here."
            action: "Find devices"
            onTriggered: page.adapter.discovering = true
        }
        EmptyState {
            visible: !page.devices.some(d => d.paired) && !!(page.adapter && page.adapter.discovering) && page.devices.length === 0
            width: parent.width
            title: "Searching."
            text: "Devices in pairing mode nearby show up here."
        }
    }
}
