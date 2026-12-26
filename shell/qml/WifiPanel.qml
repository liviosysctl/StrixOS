// The network in a quick panel, a cable first when one is in use: the switch, the nearest networks, the switch of Tailscale and the way to
// Settings › Network. Everything a network needs happens here: a saved or open one connects with
// a click, a new one with a password asks for it in the panel (again when the saved one no longer
// fits), and a click on the connected one offers Disconnect and Forget. Only a network that wants
// a login of its own (enterprise, WEP) cannot be joined; the panel says so.
// The network that is asked for its password is pinned: it stands at the top with its field, apart
// from the list, so whatever the scanner finds while the password is typed changes nothing there.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Strix

QuickPanel {
    id: root

    /// Looks for networks only while it is shown
    property bool active: false
    /// The name of the network whose password is being typed (pinned), and the network whose
    /// actions are open. The name, not the object: the scanner may lose and find the network again
    property string asking: ""
    property var acting: null
    // Another network to ask starts with an empty field, and the field takes the keys
    onAskingChanged: {
        password.text = ""
        if (asking !== "") Qt.callLater(() => password.field.forceActiveFocus())
    }
    /// The network a connection was last asked of: its failure is heard even while the list changes
    property var tried: null
    /// Why the last try did not work
    property string failed: ""

    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property var networks: root.wifi
        ? root.wifi.networks.values.filter(n => n.name !== root.asking)
            .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength)).slice(0, root.asking ? 6 : 7)
        : []
    /// The network of that name, if the scanner sees it just now
    function named(name) { return root.wifi ? root.wifi.networks.values.find(n => n.name === name) || null : null }
    Binding { target: root.wifi; property: "scannerEnabled"; value: root.active; when: root.wifi !== null }
    onActiveChanged: {
        if (active) readTailnet.running = true
        else { root.asking = ""; root.acting = null; root.failed = "" }
    }

    function open(net) { return net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe }
    function secret(net) { return [WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(net.security) }

    function choose(net) {
        root.failed = ""
        if (net.connected) {
            root.acting = root.acting === net ? null : net
        } else if (net.known || root.open(net)) {
            root.asking = ""
            root.tried = net
            net.connect()
        } else if (root.secret(net)) {
            root.asking = net.name
        } else {
            root.failed = net.name + " wants a login of its own, which Strix cannot give yet"
        }
    }

    /// Connected with a cable
    readonly property bool wired: Networking.devices.values.some(d => d.type === DeviceType.Wired && d.connected)
    /// The network it is on
    readonly property var joined: root.networks.find(n => n.connected) || null

    // A saved password that no longer fits asks again; anything else only says so
    Connections {
        target: root.tried
        function onConnectionFailed(reason) {
            const net = root.tried
            if (reason === ConnectionFailReason.NoSecrets && root.secret(net)) {
                root.failed = net.known ? "The saved password no longer fits" : "Wrong password"
                root.asking = net.name
            } else {
                root.failed = "Could not connect to " + net.name
            }
        }
    }
    // Back to the list first: from the password, and from what can be done with the network in use
    StepBack { when: root.active && root.asking !== ""; onTaken: root.asking = "" }
    StepBack { when: root.active && root.acting !== null; onTaken: root.acting = null }

    reading: root.joined ? root.joined.name : root.wired ? "Wired"
        : root.wifi === null ? "None" : !Networking.wifiEnabled ? "Off" : "Offline"
    caption: root.wired && !root.joined ? "Connected with a cable" : "Wi-Fi"
    // Without Wi-Fi in the machine there is nothing to switch
    aside: Switch {
        look: "bar"
        visible: root.wifi !== null
        checked: Networking.wifiEnabled
        enabled: Networking.wifiHardwareEnabled
        Accessible.name: "Wi-Fi"
        onToggled: { Sounds.switched(checked); Networking.wifiEnabled = checked }
    }

    QuickHint {
        visible: root.wifi !== null && !Networking.wifiHardwareEnabled
        text: "Switched off by a key or the airplane mode"
    }
    // Nothing heard yet: the places of the networks
    Sweep {
        visible: root.wifi !== null && Networking.wifiHardwareEnabled && Networking.wifiEnabled && root.networks.length === 0 && root.asking === ""
        x: Theme.space2
        width: parent.width - 2 * Theme.space2
        rows: 4
        row: Theme.control
        lines: false
        Accessible.name: "Looking for networks"
    }
    // The pinned network and its password: not a row of the list, so the list may change under it
    Column {
        visible: root.asking !== "" && Networking.wifiEnabled
        width: parent.width
        ListRow {
            width: parent.width
            iconName: "lock"
            text: root.asking
            selected: true
            detail: "Cancel"
            onClicked: root.asking = ""
        }
        Item {
            width: parent.width
            height: Theme.control + Theme.space1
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
                readonly property var net: root.named(root.asking)
                enabled: password.text.length >= (net && net.security === WifiSecurityType.Sae ? 1 : 8)
                onClicked: {
                    root.failed = ""
                    const net = root.named(root.asking)
                    if (!net) {
                        // The typed password stays: the network usually comes back with the next scan
                        root.failed = root.asking + " is out of reach just now"
                        return
                    }
                    root.tried = net
                    net.connectWithPsk(password.text)
                    password.text = ""
                    root.asking = ""
                }
            }
        }
    }
    Repeater {
        model: Networking.wifiEnabled ? root.networks : []
        Column {
            id: entry
            required property var modelData
            width: parent.width

            ListRow {
                width: parent.width
                iconName: entry.modelData.known || entry.modelData.connected || root.open(entry.modelData) ? "wifi" : "lock"
                busy: entry.modelData.stateChanging && !entry.modelData.connected
                text: entry.modelData.name
                selected: entry.modelData.connected
                detail: entry.modelData.connected ? "Connected" : entry.modelData.stateChanging ? "Connecting"
                    : entry.modelData.known ? "Saved"
                    : !root.open(entry.modelData) && !root.secret(entry.modelData) ? "Needs a login"
                    : Math.round(entry.modelData.signalStrength * (entry.modelData.signalStrength > 1 ? 1 : 100)) + "%"
                onClicked: root.choose(entry.modelData)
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
        color: Theme.error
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
        height: Theme.control + Theme.space2
        Switch {
            x: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            look: "bar"
            text: "Tailscale"
            checked: root.tailnet
            enabled: !setTailnet.running
            onToggled: {
                Sounds.switched(checked)
                root.tailnet = checked
                setTailnet.command = ["strix-tailnet", checked ? "on" : "off"]
                setTailnet.running = true
            }
        }
    }
    ListRow { width: parent.width; iconName: "settings"; text: "Network settings"; onClicked: root.settings("network") }
}
