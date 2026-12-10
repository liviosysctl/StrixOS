// Settings › Phone: the phones paired with this desktop, and pairing a new one with the QR code
// the link service makes (packages/link). The code holds this desktop's key, a one-time token and
// its addresses; it is drawn here in the theme's colours, always dark on light, and is valid for
// five minutes. Below it: which kinds of notice go to the phone, and its macro keys.
import QtQuick
import Strix

Column {
    id: page

    property bool active: false
    spacing: Theme.space2

    readonly property var pairing: PhoneLink.status.pairing || null
    /// Each kind of notice with whether it goes to the phone: { command: true, ... }
    property var notices: ({})
    readonly property var kinds: [
        { kind: "command", title: "Long commands that end", text: "A command in a terminal that ran a minute or longer, while nobody looks at it" },
        { kind: "desktop", title: "Notifications while locked", text: "What this desktop notifies while its screen is locked" },
        { kind: "login", title: "Logins over SSH", text: "Every login over SSH, with where it came from" },
        { kind: "update", title: "The end of an update", text: "When an update of the distribution is done or could not start" },
        { kind: "warning", title: "Warnings", text: "A disk that is almost full, a processor that runs hot" }
    ]

    // The code goes away with the page; what the service keeps is read when it comes
    onActiveChanged: {
        if (!active && page.pairing)
            PhoneLink.stopPairing()
        if (active && PhoneLink.running) {
            PhoneLink.call("notices", {}, result => page.notices = result)
            macros.load()
        }
    }

    Label { textStyle: "title"; color: Theme.text; text: "Phone" }

    Label {
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "body"
        color: Theme.textMuted
        text: "The Strix app on the phone sends files, links and the clipboard to this desktop and back, "
            + "controls what plays, works as touchpad and keyboard, and locks or wakes the desktop. "
            + "It hears when a long command in a terminal ends, of notifications while the screen is locked "
            + "and of logins over SSH, and it follows and starts the update. "
            + "It shows how busy the desktop is, its desks and windows, and macro keys for the window in front. "
            + "Notes and files it leaves for this desktop wait in the inbox of the phone's panel; "
            + "it takes entries of the clipboard history and finds, opens and fetches files of the home folder. "
            + "Text it photographs lands on the clipboard here, and the phone can be this desktop's microphone. "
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

    // The QR code, solid, in the colours of the text and the background of the theme. Its modules
    // are the darker of the two in every god and variant: a reader looks for dark modules on a
    // light ground and does not find a code drawn the other way round
    Rectangle {
        id: sheet
        visible: page.pairing !== null
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property var rows: page.pairing ? page.pairing.rows : []
        readonly property int modules: rows.length
        readonly property real cell: modules > 0 ? Math.floor(320 / modules) : 0
        function brightness(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
        readonly property bool lightText: brightness(Theme.text) > brightness(Theme.background)
        readonly property color ink: lightText ? Theme.background : Theme.text
        width: modules * cell + 2 * Theme.space5
        height: width
        radius: Theme.radiusMd
        color: lightText ? Theme.text : Theme.background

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
                    color: modelData === "1" ? sheet.ink : "transparent"
                }
            }
        }
        Entrance {}
    }

    Label { textStyle: "heading"; color: Theme.text; text: "Tell the phone"; topPadding: Theme.space3 }

    Repeater {
        model: page.kinds
        SettingRow {
            required property var modelData
            width: page.width
            title: modelData.title
            text: modelData.text
            Switch {
                checked: page.notices[modelData.kind] !== false
                enabled: PhoneLink.running
                onToggled: PhoneLink.call("notices.set", { kind: modelData.kind, on: checked }, result => page.notices = result)
            }
        }
    }

    PhoneMacros {
        id: macros
        width: parent.width
    }
}
