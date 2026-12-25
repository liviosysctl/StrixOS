// One Bluetooth device on Settings › Bluetooth: connect and disconnect, pair a new one, forget one.
import QtQuick
import Strix

SettingsRow {
    id: root

    /// The device (Quickshell.Bluetooth)
    required property var device
    signal forget()

    readonly property string charge: root.device.batteryAvailable
        ? Math.round(root.device.battery * (root.device.battery > 1 ? 1 : 100)) + "% battery" : ""
    /// The names BlueZ gives the kinds of devices, as symbols
    function symbol(icon) {
        const kinds = { "input-mouse": "mouse", "input-keyboard": "keyboard", "input-gaming": "gamepad-2", "phone": "smartphone", "computer": "monitor", "printer": "file-text", "camera-photo": "camera" }
        return kinds[icon] || (String(icon).startsWith("audio") ? "music" : "bluetooth")
    }

    iconName: root.symbol(root.device.icon || "")
    title: root.device.name || root.device.address
    // The button says whether it is connected; how full it is only the device can
    value: root.device.pairing ? "Pairing" : !root.device.connected ? "" : root.charge || "Connected"

    IconButton {
        id: drop
        visible: root.device.paired
        anchors.verticalCenter: parent.verticalCenter
        iconName: "trash-2"
        Accessible.name: "Forget " + root.title
        onClicked: root.forget()
        ToolTip { text: "Forget"; visible: drop.hovered }
    }
    Button {
        width: 104
        anchors.verticalCenter: parent.verticalCenter
        variant: root.device.connected ? "default" : "quiet"
        text: !root.device.paired ? "Pair" : root.device.connected ? "Disconnect" : "Connect"
        loading: root.device.pairing
        onClicked: {
            if (!root.device.paired) { root.device.trusted = true; root.device.pair() }
            else if (root.device.connected) root.device.disconnect()
            else root.device.connect()
        }
    }
}
