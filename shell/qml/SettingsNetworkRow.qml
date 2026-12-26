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
    /// Whether it can be forgotten here: only where the page can ask first
    property bool forgets: true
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
    SettingsBin {
        visible: root.net.known && root.forgets
        anchors.verticalCenter: parent.verticalCenter
        text: "Forget"
        what: root.net.name
        onClicked: root.forget()
    }
    Button {
        width: 112
        anchors.verticalCenter: parent.verticalCenter
        // One word stands out: the way out of the network in use
        variant: root.net.connected ? "default" : "quiet"
        text: root.net.connected ? "Disconnect" : "Connect"
        loading: root.net.stateChanging
        onClicked: root.net.connected ? root.net.disconnect() : root.join()
    }
}
