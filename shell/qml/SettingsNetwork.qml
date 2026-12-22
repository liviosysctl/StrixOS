// Settings › Network: Wi-Fi on and off, the networks around, joining, leaving and forgetting them,
// and the cable. NetworkManager through Quickshell.Networking; it looks for networks only while the
// page is on screen. The welcome shows this page too, without the window of Settings.
// The network that is asked for its password stands above the list with its field, so the list may
// change with every scan while the password is typed.
import QtQuick
import Quickshell.Networking
import Strix

SettingsPage {
    id: page

    readonly property var devices: Networking.devices.values
    readonly property var wifi: page.devices.find(d => d.type === DeviceType.Wifi) || null
    readonly property var wired: page.devices.find(d => d.type === DeviceType.Wired) || null
    readonly property bool on: page.wifi !== null && Networking.wifiEnabled
    readonly property var joined: page.wifi ? page.wifi.networks.values.find(n => n.connected) || null : null
    /// The network the machine is on, for the welcome
    readonly property string reading: page.joined ? page.joined.name : page.wired && page.wired.connected ? "Wired" : "Offline"

    /// The name of the network that is asked for its password. The name, not the object: the
    /// scanner may lose and find the network again
    property string asking: ""
    /// The network a connection was last asked of: its failure is heard while the list changes
    property var tried: null
    property string error: ""
    /// The list shows the strongest first and the rest when asked
    property bool all: false
    readonly property int few: 8
    readonly property var networks: page.on
        ? page.wifi.networks.values.filter(n => n.name !== "" && n.name !== page.asking)
            .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))
        : []
    function named(name) { return page.wifi ? page.wifi.networks.values.find(n => n.name === name) || null : null }

    status: page.joined ? "Connected to " + page.joined.name
        : page.wired && page.wired.connected ? "Connected by cable"
        : page.on ? "Not connected" : page.wifi ? "Wi-Fi is off" : "No network"

    onActiveChanged: if (!active) { page.asking = ""; page.all = false; page.error = "" }
    Binding { target: page.wifi; property: "scannerEnabled"; value: page.active; when: page.wifi !== null }

    function join(net) {
        page.error = ""
        page.tried = net
        const open = net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe
        if (net.known || open) net.connect()
        else page.asking = net.name
    }

    Connections {
        target: page.tried
        function onConnectionFailed(reason) {
            const name = page.tried.name
            const wrong = reason === ConnectionFailReason.NoSecrets
            page.error = wrong ? "The password of " + name + " was not accepted. Type it again."
                : "Could not connect to " + name + ": " + ConnectionFailReason.toString(reason)
            if (wrong) page.asking = name
        }
    }

    SettingsGroup {
        SettingsSwitch {
            row: "wifi"
            title: "Wi-Fi"
            text: page.wifi === null ? "This machine has no Wi-Fi"
                : !Networking.wifiHardwareEnabled ? "Turned off by a key or by flight mode" : ""
            checked: page.on
            fixed: page.wifi === null || !Networking.wifiHardwareEnabled
            onToggled: on => Networking.wifiEnabled = on
        }
        SettingsRow {
            row: "wired"
            title: "Cable"
            text: !page.wired ? "No network port found" : page.wired.connected ? "Connected" : "Nothing plugged in"
            Icon { visible: !!page.wired && page.wired.connected; name: "check"; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    SettingsGroup {
        title: "Networks"
        visible: page.on
        SettingsPassword {
            visible: page.asking !== ""
            network: page.asking
            error: page.error
            onCancelled: { page.release(); page.asking = ""; page.error = "" }
            onGiven: secret => {
                const net = page.named(page.asking)
                if (!net) { page.error = page.asking + " is out of reach just now"; return }
                page.error = ""
                page.tried = net
                net.connectWithPsk(secret)
                page.release()
                page.asking = ""
            }
        }
        SettingsRow {
            visible: page.error !== "" && page.asking === ""
            iconName: "circle-alert"
            title: "Not connected"
            text: page.error
            problem: true
        }
        Repeater {
            model: page.all ? page.networks : page.networks.slice(0, page.few)
            SettingsNetworkRow {
                required property var modelData
                net: modelData
                onJoin: page.join(modelData)
                onForget: {
                    // Kept by itself: the row may be gone from the list before the answer
                    const net = modelData
                    page.confirm({
                        title: "Forget " + net.name + "?",
                        text: "This machine will not join it by itself any more. To use it again you need its password.",
                        accept: "Forget"
                    }, () => net.forget())
                }
            }
        }
        SettingsRow {
            visible: !page.all && page.networks.length > page.few
            title: "Show " + (page.networks.length - page.few) + " more"
            link: true
            onPressed: page.all = true
        }
        SettingsEmpty {
            visible: page.networks.length === 0 && page.asking === ""
            iconName: "wifi"
            title: "Looking for networks"
            text: "What is in reach shows up here, the strongest first."
        }
    }
}
