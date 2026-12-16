// Wi-Fi in a quick panel: the switch, the nearest networks, the switch of Tailscale and the way to
// Settings › Network. Everything a network needs happens here: a saved or open one connects with
// a click, a new one with a password asks for it in the panel (again when the saved one no longer
// fits), and a click on the connected one offers Disconnect and Forget. Only a network that wants
// a login of its own (enterprise, WEP) cannot be joined; the panel says so.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Strix

QuickPanel {
    id: root

    /// Looks for networks only while it is shown
    property bool active: false
    /// The network whose password is being typed, and the one whose actions are open
    property var asking: null
    property var acting: null
    /// Why the last try did not work
    property string failed: ""

    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var networks: root.wifi
        ? root.wifi.networks.values.slice().sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength)).slice(0, 7)
        : []
    Binding { target: root.wifi; property: "scannerEnabled"; value: root.active; when: root.wifi !== null }
    onActiveChanged: {
        if (active) readTailnet.running = true
        else { root.asking = null; root.acting = null; root.failed = "" }
    }

    function open(net) { return net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe }
    function secret(net) { return [WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(net.security) }

    function choose(net) {
        root.failed = ""
        if (net.connected) {
            root.acting = root.acting === net ? null : net
        } else if (net.known || root.open(net)) {
            root.asking = null
            net.connect()
        } else if (root.secret(net)) {
            root.asking = root.asking === net ? null : net
        } else {
            root.failed = net.name + " wants a login of its own, which Strix cannot give yet"
        }
    }

    /// The network it is on
    readonly property var joined: root.networks.find(n => n.connected) || null
    reading: root.wifi === null ? "None" : !Networking.wifiEnabled ? "Off" : root.joined ? root.joined.name : "Offline"
    caption: "Wi-Fi"
    aside: Switch {
        checked: Networking.wifiEnabled
        enabled: Networking.wifiHardwareEnabled && root.wifi !== null
        onToggled: Networking.wifiEnabled = checked
    }

    QuickHint {
        visible: root.wifi === null || !Networking.wifiEnabled || root.networks.length === 0
        text: root.wifi === null ? "No Wi-Fi on this machine"
            : !Networking.wifiHardwareEnabled ? "Switched off by a key or the airplane mode"
            : !Networking.wifiEnabled ? "Wi-Fi is off" : "Looking for networks"
    }
    Repeater {
        model: Networking.wifiEnabled ? root.networks : []
        Column {
            id: entry
            required property var modelData
            width: parent.width

            // A saved password that no longer fits asks again; anything else only says so
            Connections {
                target: entry.modelData
                function onConnectionFailed(reason) {
                    if (reason === ConnectionFailReason.NoSecrets && root.secret(entry.modelData)) {
                        root.failed = entry.modelData.known ? "The saved password no longer fits" : "Wrong password"
                        root.asking = entry.modelData
                    } else {
                        root.failed = "Could not connect to " + entry.modelData.name
                    }
                }
            }

            ListRow {
                width: parent.width
                iconName: entry.modelData.known || entry.modelData.connected || root.open(entry.modelData) ? "wifi" : "lock"
                text: entry.modelData.name
                selected: entry.modelData.connected
                detail: entry.modelData.connected ? "Connected" : entry.modelData.stateChanging ? "Connecting"
                    : entry.modelData.known ? "Saved"
                    : !root.open(entry.modelData) && !root.secret(entry.modelData) ? "Needs a login"
                    : Math.round(entry.modelData.signalStrength * (entry.modelData.signalStrength > 1 ? 1 : 100)) + "%"
                onClicked: root.choose(entry.modelData)
            }
            // The password, typed where the network is
            Item {
                visible: root.asking === entry.modelData
                width: parent.width
                height: Theme.control + Theme.space1
                onVisibleChanged: if (visible) { password.text = ""; password.forceActiveFocus() }
                TextField {
                    id: password
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.space2
                    anchors.right: join.left
                    anchors.rightMargin: Theme.space1
                    anchors.verticalCenter: parent.verticalCenter
                    echoMode: TextInput.Password
                    placeholderText: "Password"
                    onAccepted: if (join.enabled) join.clicked()
                }
                Button {
                    id: join
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.space2
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Join"
                    variant: "primary"
                    // WPA wants 8 characters at least; WPA3 (SAE) takes any
                    enabled: password.text.length >= (entry.modelData.security === WifiSecurityType.Sae ? 1 : 8)
                    onClicked: {
                        root.failed = ""
                        entry.modelData.connectWithPsk(password.text)
                        password.text = ""
                        root.asking = null
                    }
                }
            }
            // What can be done with the network in use
            Row {
                visible: root.acting === entry.modelData && entry.modelData.connected
                x: Theme.space2
                height: Theme.control + Theme.space1
                spacing: Theme.space1
                Button {
                    text: "Disconnect"
                    onClicked: { root.acting = null; entry.modelData.disconnect() }
                }
                Button {
                    text: "Forget"
                    variant: "danger"
                    onClicked: { root.acting = null; entry.modelData.forget() }
                }
            }
        }
    }
    QuickHint {
        visible: root.failed !== ""
        text: root.failed
    }

    // Tailscale (strix-tailnet): the first time it is turned on, the page to sign in opens
    property bool tailnet: false
    Process {
        id: readTailnet
        command: ["strix-tailnet", "state"]
        stdout: StdioCollector { onStreamFinished: root.tailnet = text.trim() === "on" }
    }
    Process {
        id: setTailnet
        onExited: readTailnet.running = true
    }
    Component.onCompleted: readTailnet.running = true
    Item {
        width: parent.width
        height: Theme.control
        Switch {
            x: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            text: "Tailscale"
            checked: root.tailnet
            enabled: !setTailnet.running
            onToggled: {
                root.tailnet = checked
                setTailnet.command = ["strix-tailnet", checked ? "on" : "off"]
                setTailnet.running = true
            }
        }
    }
    ListRow { width: parent.width; iconName: "settings"; text: "Network settings"; onClicked: root.settings("network") }
}
