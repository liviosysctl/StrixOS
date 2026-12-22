// Settings › Bluetooth: on and off, your devices with their battery, and what is near while it
// searches. BlueZ through Quickshell.Bluetooth. Searching stops when the page is left.
import QtQuick
import Quickshell.Bluetooth
import Strix

SettingsPage {
    id: page

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: !!(page.adapter && page.adapter.enabled)
    readonly property bool searching: page.on && page.adapter.discovering
    readonly property var devices: page.on
        ? page.adapter.devices.values.slice().sort((a, b) => (b.connected - a.connected) || (a.name || "").localeCompare(b.name || ""))
        : []
    readonly property var mine: page.devices.filter(d => d.paired)
    // Without a name it is a passer-by nobody wants to pair with
    readonly property var near: page.devices.filter(d => !d.paired && (d.name || "") !== "")
    readonly property var linked: page.mine.filter(d => d.connected)

    status: page.adapter === null ? "This machine has no Bluetooth"
        : !page.on ? "Off"
        : page.linked.length > 0 ? "Connected to " + page.linked.map(d => d.name).join(", ") : "On, nothing connected"

    function search(on) { if (page.adapter) page.adapter.discovering = on }
    onActiveChanged: if (!active && page.searching) search(false)

    SettingsGroup {
        SettingsSwitch {
            row: "bluetooth"
            title: "Bluetooth"
            text: page.adapter === null ? "No adapter found. Plug one in, or turn it on in the firmware." : ""
            checked: page.on
            fixed: page.adapter === null
            onToggled: on => page.adapter.enabled = on
        }
    }

    SettingsGroup {
        title: "Your devices"
        visible: page.on
        Repeater {
            model: page.mine
            SettingsBluetoothRow {
                required property var modelData
                device: modelData
                onForget: {
                    // Kept by itself: the row may be gone from the list before the answer
                    const gone = modelData
                    page.confirm({
                        title: "Forget " + gone.name + "?",
                        text: "To use it again it has to be paired again.",
                        accept: "Forget"
                    }, () => gone.forget())
                }
            }
        }
        SettingsEmpty {
            visible: page.mine.length === 0
            iconName: "bluetooth"
            title: "Nothing paired yet"
            text: "Put the device into pairing mode, then search for it."
            action: page.searching ? "" : "Search"
            primary: true
            onTriggered: page.search(true)
        }
    }

    SettingsGroup {
        title: "Near you"
        visible: page.on && (page.searching || page.mine.length > 0)
        aside: Button {
            variant: "quiet"
            text: page.searching ? "Stop" : "Search"
            loading: page.searching
            onClicked: page.search(!page.searching)
        }
        Repeater {
            model: page.searching ? page.near : []
            SettingsBluetoothRow { required property var modelData; device: modelData }
        }
        SettingsEmpty {
            visible: !page.searching || page.near.length === 0
            title: page.searching ? "Searching" : "Not searching"
            text: page.searching ? "Devices in pairing mode show up here." : "Search finds devices that are in pairing mode."
        }
    }
}
