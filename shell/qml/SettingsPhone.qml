// Settings › Phone: the phones paired with this desktop, and pairing a new one with the QR code
// the link service makes (packages/link). The code holds this desktop's key, a one-time token and
// its addresses; it is drawn here in the theme's colours and is valid for five minutes.
import QtQuick
import Strix

Column {
    id: page

    property bool active: false
    spacing: Theme.space2

    readonly property var pairing: PhoneLink.status.pairing || null

    // The code goes away with the page
    onActiveChanged: if (!active && page.pairing) PhoneLink.stopPairing()

    Label { textStyle: "title"; color: Theme.text; text: "Phone" }

    Label {
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "body"
        color: Theme.textMuted
        text: "The Strix app on the phone sends files, links and the clipboard to this desktop and back, "
            + "controls what plays, works as touchpad and keyboard, and locks or wakes the desktop. "
            + "The two talk directly, at home and over Tailscale."
    }

    SettingRow {
        width: parent.width
        visible: !PhoneLink.running
        title: "The link service is not running"
        text: "It starts with the session; logging out and in again starts it."
    }

    Repeater {
        model: PhoneLink.devices
        SettingRow {
            required property var modelData
            width: page.width
            title: modelData.name
            text: (modelData.connected ? (modelData.via === "tailnet" ? "Connected over Tailscale" : "Connected") : "Not connected")
                + (modelData.battery !== null && modelData.battery !== undefined ? " · battery " + modelData.battery + "%" : "")
                + " · key " + modelData.short
            Row {
                spacing: Theme.space2
                Button {
                    visible: modelData.connected
                    text: "Ring"
                    iconName: "bell"
                    onClicked: PhoneLink.ring()
                }
                Button {
                    variant: "quiet"
                    text: "Forget"
                    onClicked: PhoneLink.forget(modelData.fingerprint)
                }
            }
        }
    }

    SettingRow {
        width: parent.width
        title: page.pairing ? "Scan this code with the Strix app" : "Pair a phone"
        text: page.pairing ? "Valid for five minutes. The key of this desktop is " + PhoneLink.status.fingerprint + "."
            : PhoneLink.paired !== "" ? PhoneLink.paired + " is paired." : ""
        Button {
            variant: page.pairing ? "quiet" : "primary"
            iconName: page.pairing ? "" : "smartphone"
            text: page.pairing ? "Cancel" : "Pair a phone"
            enabled: PhoneLink.running
            onClicked: page.pairing ? PhoneLink.stopPairing() : PhoneLink.startPairing()
        }
    }

    // The QR code: dark modules of the background on the colour of the text, solid, so every
    // camera reads it in every god and variant
    Rectangle {
        visible: page.pairing !== null
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property var rows: page.pairing ? page.pairing.rows : []
        readonly property int modules: rows.length
        readonly property real cell: modules > 0 ? Math.floor(240 / modules) : 0
        width: modules * cell + 2 * Theme.space5
        height: width
        radius: Theme.radiusMd
        color: Theme.text

        Grid {
            id: code
            x: Theme.space5
            y: Theme.space5
            columns: parent.modules
            Repeater {
                model: parent.parent.rows.join("").split("")
                Rectangle {
                    required property string modelData
                    width: code.parent.cell
                    height: width
                    color: modelData === "1" ? Theme.background : "transparent"
                }
            }
        }
        Entrance {}
    }
}
