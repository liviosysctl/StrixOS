// The connection and what goes over it: in and out over the last minute and a half, on one scale that lifts what is
// small, as one sends far less than one fetches.
import QtQuick
import Quickshell
import Quickshell.Networking
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    opens: "Open the network settings"
    onOpened: Quickshell.execDetached(["strix-settings", "network"])

    Use { of: Traffic; when: widget.live }
    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi && d.connected) || null
    readonly property var wired: Networking.devices.values.find(d => d.type === DeviceType.Wired && d.connected) || null
    readonly property var network: wifi ? wifi.networks.values.find(n => n.connected) || null : null
    /// Without NetworkManager nothing says whether there is a connection: traffic says there is
    readonly property bool told: Networking.devices.values.length > 0
    readonly property bool there: !told || wifi !== null || wired !== null
    readonly property string name: wired ? "Wired" : network ? network.name : wifi ? "Wi-Fi" : told ? "" : "Network"
    readonly property real strength: network && network.signalStrength !== undefined ? network.signalStrength : 0
    readonly property string signal_: wired || !network ? "" : strength >= 0.7 ? "Strong" : strength >= 0.4 ? "Fair" : "Weak"
    readonly property var steps: [5e5, 1e6, 5e6, 1e7, 5e7, 1e8, 5e8, 1e9]
    readonly property var down: Words.rate(Traffic.down)
    readonly property var up: Words.rate(Traffic.up)
    function words(v) { return Words.rate(v).join(" ") }

    Nothing {
        visible: !widget.there
        iconName: "wifi-off"
        title: "Not connected"
        text: widget.small ? "" : "No cable and no Wi-Fi."
        action: widget.small ? "" : "Find a network"
        onTriggered: widget.opened()
    }

    Item {
        id: flow
        anchors { fill: parent; topMargin: widget.large ? 48 : 0 }
        visible: widget.there
        // Tall there is no room for two figures beside one another
        readonly property bool stacked: widget.tall
        Reading { id: got; width: widget.small || flow.stacked ? parent.width : (parent.width - Theme.space5) / 2; caption: widget.small ? widget.name : "Download"; value: widget.down[0]; unit: widget.down[1] }
        Reading { id: sent; visible: !widget.small; x: flow.stacked ? 0 : parent.width - width; y: flow.stacked ? got.height + Theme.space3 : 0; width: got.width; caption: "Upload"; detail: widget.wide ? widget.name : ""; value: widget.up[0]; unit: widget.up[1] }
        // What comes in is lit, what goes out runs quietly behind it
        Graph {
            taken: widget.small || flow.stacked ? got.reach : sent.x + sent.reach
            anchors.bottom: parent.bottom
            width: parent.width
            height: parent.height - (flow.stacked ? sent.y : 0) - 64 - Theme.space3
            values: Traffic.downs
            quiet: Traffic.ups
            steps: widget.steps
            bend: 0.36
            words: v => widget.words(v)
            told: ago => widget.words(Traffic.ups[Traffic.ups.length - 1 - Math.round(ago / beat)] || 0) + " up, " + when(ago)
        }
    }
    // Large: over both, which connection it is
    Item {
        visible: widget.large && widget.there
        width: parent.width
        height: 32
        Signal { id: waves; visible: !!widget.wifi; width: 32; height: 26; strength: widget.strength }
        Icon { visible: !widget.wifi; size: 24; name: "globe" }
        Label { x: 44; y: -2; width: parent.width - x; elide: Text.ElideRight; text: widget.name; textStyle: "subtitle" }
        Label { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: widget.signal_ !== "" ? widget.signal_ + ", " + Words.percent(widget.strength) + " %" : ""; textStyle: "caption"; color: Theme.textMuted }
    }
}
