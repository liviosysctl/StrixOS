// One Wi-Fi network on Settings › Network: a press joins it, the one in use can be left, a known
// one can be forgotten.
import QtQuick
import Quickshell.Networking
import Strix

SettingsRow {
    id: root

    /// The network (Quickshell.Networking)
    required property var net
    readonly property real strength: root.net.signalStrength > 1 ? root.net.signalStrength / 100 : root.net.signalStrength
    readonly property bool open: root.net.security === WifiSecurityType.Open
    signal join()
    signal forget()

    title: root.net.name
    value: root.net.connected ? "Connected" : root.net.stateChanging ? "Connecting" : root.net.known ? "Saved" : root.open ? "No password" : ""
    pressable: !root.net.connected && !root.net.stateChanging
    onPressed: root.join()

    Signal {
        width: 20
        height: 16
        anchors.verticalCenter: parent.verticalCenter
        strength: root.strength
    }
    IconButton {
        id: drop
        visible: root.net.known
        anchors.verticalCenter: parent.verticalCenter
        iconName: "trash-2"
        Accessible.name: "Forget " + root.net.name
        onClicked: root.forget()
        ToolTip { text: "Forget"; visible: drop.hovered }
    }
    Button {
        width: 104
        anchors.verticalCenter: parent.verticalCenter
        // One word stands out: the way out of the network in use
        variant: root.net.connected ? "default" : "quiet"
        text: root.net.connected ? "Disconnect" : "Connect"
        loading: root.net.stateChanging
        onClicked: root.net.connected ? root.net.disconnect() : root.join()
    }
}
