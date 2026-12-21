// Settings › Network: Wi-Fi on and off, the networks around with their signal, connect (with the
// password when the network asks for one and is not known yet), disconnect and forget. A cable
// shows as Wired. NetworkManager through Quickshell.Networking; scanning only while visible.
// The network that is asked for its password is pinned above the list with its field, so the list
// may change with every scan while the password is typed.
import QtQuick
import Quickshell.Networking
import Strix

SettingsPage {
    id: page

    /// The head of the page: the network the machine is on
    readonly property var joined: page.wifi ? page.wifi.networks.values.find(n => n.connected) || null : null
    readonly property string reading: page.joined ? page.joined.name : page.wired && page.wired.connected ? "Wired" : "Offline"
    readonly property string caption: page.joined ? "Wi-Fi" : "Network"

    /// The page is on screen: scan for networks
    property bool active: false
    /// The name of the network that is asked for its password (pinned). The name, not the object:
    /// the scanner may lose and find the network again
    property string asking: ""
    /// The network a connection was last asked of: its failure is heard while the list changes
    property var tried: null
    onAskingChanged: {
        secret.text = ""
        if (asking !== "") Qt.callLater(() => secret.forceActiveFocus())
    }
    onActiveChanged: if (!active) asking = ""
    property string error: ""

    readonly property var devices: Networking.devices.values
    readonly property var wifi: page.devices.find(d => d.type === DeviceType.Wifi) || null
    readonly property var wired: page.devices.find(d => d.type === DeviceType.Wired) || null
    readonly property var networks: page.wifi
        ? page.wifi.networks.values.filter(n => n.name !== page.asking).sort((a, b) => (b.connected - a.connected) || (b.signalStrength - a.signalStrength))
        : []
    function named(name) { return page.wifi ? page.wifi.networks.values.find(n => n.name === name) || null : null }

    Binding { target: page.wifi; property: "scannerEnabled"; value: page.active; when: page.wifi !== null }

    function join(net) {
        page.error = ""
        page.tried = net
        if (net.known) { net.connect(); return }
        page.asking = net.name
    }

    Connections {
        target: page.tried
        function onConnectionFailed(reason) {
            page.error = page.tried.name + ": " + ConnectionFailReason.toString(reason)
            if (reason === ConnectionFailReason.NoSecrets) page.asking = page.tried.name
        }
    }

    SettingGroup {
        title: "Connection"
        SettingRow {
            width: parent.width
            title: "Wi-Fi"
            text: !Networking.wifiHardwareEnabled ? "Switched off by a key or the airplane mode"
                : page.wifi === null ? "No Wi-Fi on this machine"
                : !Networking.wifiEnabled ? "Off; turn it on to see the networks around" : ""
            Switch {
                checked: Networking.wifiEnabled
                enabled: Networking.wifiHardwareEnabled && page.wifi !== null
                onToggled: { Sounds.switched(checked); Networking.wifiEnabled = checked }
            }
        }
        SettingRow {
            visible: page.wired !== null
            width: parent.width
            title: "Wired"
            text: page.wired && page.wired.connected ? "Connected" : "No cable"
        }
    }

    // The networks around, while Wi-Fi is on
    SettingGroup {
        title: "Networks"
        visible: page.wifi !== null && Networking.wifiEnabled
        aside: Pager { id: networkPages; count: Networking.wifiEnabled ? page.networks.length : 0; per: 8 }
        Label {
            visible: page.error !== ""
            textStyle: "caption"
            color: Theme.error
            text: page.error
        }
        // The pinned network and its password
        SettingRow {
            visible: page.asking !== "" && Networking.wifiEnabled
            width: parent.width
            title: page.asking
            text: "Password"
            TextField {
                id: secret
                width: 240
                echoMode: TextInput.Password
                placeholderText: "Password"
                onAccepted: if (go.enabled) go.clicked()
                Keys.onEscapePressed: page.asking = ""
            }
            Button {
                id: go
                text: "Join"
                variant: "primary"
                enabled: secret.text.length >= 8
                onClicked: {
                    const net = page.named(page.asking)
                    if (!net) {
                        page.error = page.asking + " is out of reach just now"
                        return
                    }
                    page.error = ""
                    page.tried = net
                    net.connectWithPsk(secret.text)
                    page.asking = ""
                }
            }
            Button { text: "Cancel"; variant: "quiet"; onClicked: page.asking = "" }
        }
        Repeater {
            model: Networking.wifiEnabled ? page.networks.slice(networkPages.from, networkPages.to) : []
            Item {
                required property var modelData
                width: parent.width
                height: column.implicitHeight + Theme.space2

                Column {
                    id: column
                    width: parent.width
                    spacing: Theme.space1

                    Row {
                        width: parent.width
                        spacing: Theme.space2
                        Icon { name: "wifi"; color: modelData.connected ? Theme.accentText : Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 260
                            elide: Text.ElideRight
                            textStyle: "label"
                            color: Theme.text
                            text: modelData.name
                        }
                        Meter {
                            anchors.verticalCenter: parent.verticalCenter
                            label: ""
                            value: modelData.signalStrength > 1 ? modelData.signalStrength / 100 : modelData.signalStrength
                            valueText: ""
                        }
                        Button {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: modelData.connected
                            text: "Disconnect"
                            onClicked: modelData.disconnect()
                        }
                        Button {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !modelData.connected
                            variant: "primary"
                            loading: modelData.stateChanging
                            text: "Connect"
                            onClicked: page.join(modelData)
                        }
                        Button {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: modelData.known
                            variant: "quiet"
                            text: "Forget"
                            onClicked: modelData.forget()
                        }
                    }
                }
            }
        }
        EmptyState {
            visible: page.networks.length === 0 && page.asking === ""
            width: parent.width
            title: "Searching for networks."
            text: "The networks in reach show up here, the strongest first."
        }
    }
}
