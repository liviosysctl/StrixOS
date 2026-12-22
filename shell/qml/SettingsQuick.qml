// The settings used most, on the first page of Settings, as the controls themselves: the volume, the
// network, Bluetooth, the night light, dark or light, the power profile.
import QtQuick
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Strix

SettingsGroup {
    id: root

    property var settings: null
    property bool active: false

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool heard: !!(root.sink && root.sink.audio)
    PwObjectTracker { objects: root.sink ? [root.sink] : [] }

    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var wired: Networking.devices.values.find(d => d.type === DeviceType.Wired) || null
    readonly property var joined: root.wifi ? root.wifi.networks.values.find(n => n.connected) || null : null

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var linked: root.adapter ? root.adapter.devices.values.filter(d => d.connected) : []

    title: "Used most"

    SettingsRow {
        visible: root.heard
        title: "Volume"
        text: root.heard ? root.sink.description || root.sink.nickname || root.sink.name : ""
        SettingsVolume { width: 240; node: root.sink }
    }
    SettingsRow {
        visible: !root.heard
        title: "Volume"
        text: "No speakers or headphones found"
        link: true
        onPressed: root.settings.go("sound", "")
    }
    SettingsRow {
        title: "Network"
        text: root.joined ? root.joined.name : root.wired && root.wired.connected ? "Connected by cable" : "Offline"
        link: true
        onPressed: root.settings.go("network", "")
    }
    SettingsSwitch {
        visible: root.adapter !== null
        title: "Bluetooth"
        text: root.linked.length > 0 ? root.linked.map(d => d.name).join(", ") : root.adapter && root.adapter.enabled ? "Nothing connected" : "Off"
        checked: !!(root.adapter && root.adapter.enabled)
        onToggled: on => root.adapter.enabled = on
    }
    SettingsNight { active: root.active }
    SettingsVariant { picker: root.settings ? root.settings.picker : null }
    SettingsProfile {}
}
