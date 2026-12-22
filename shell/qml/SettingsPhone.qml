// Settings › Phone: the phones paired with this desktop, and pairing a new one with the QR code of
// the link service (packages/link): it holds this desktop's key, a one-time token and its addresses
// and is good for five minutes. Then what the phone is told, and its macro keys (PhoneMacros).
import QtQuick
import Strix

SettingsPage {
    id: page

    readonly property var pairing: PhoneLink.status.pairing || null
    readonly property var devices: PhoneLink.devices || []
    readonly property var linked: page.devices.filter(d => d.connected)
    /// Each kind of notice with whether it goes to the phone: { command: true, ... }
    property var notices: ({})
    readonly property var kinds: [
        { kind: "command", title: "A long command has ended", text: "One that ran for a minute or more, while nobody was looking" },
        { kind: "desktop", title: "Notifications while locked", text: "" },
        { kind: "login", title: "Logins over SSH", text: "With where they come from" },
        { kind: "update", title: "The end of an update", text: "" },
        { kind: "warning", title: "Warnings", text: "A disk that is nearly full, a processor that runs hot" }
    ]

    status: !PhoneLink.running ? "The link service is not running"
        : page.linked.length > 0 ? page.linked.map(d => d.name).join(", ") + (page.linked.length === 1 ? " is connected" : " are connected")
        : page.devices.length > 0 ? "Not connected" : "No phone paired"

    // The code goes away with the page; what the service keeps is read when it comes
    onActiveChanged: {
        if (!active && page.pairing) PhoneLink.stopPairing()
        if (active && PhoneLink.running) {
            PhoneLink.call("notices", {}, result => page.notices = result)
            macros.load()
        }
    }

    SettingsGroup {
        title: "Phones"
        aside: Button {
            visible: page.devices.length > 0 && !page.pairing
            variant: "quiet"
            iconName: "plus"
            text: "Pair another"
            enabled: PhoneLink.running
            onClicked: PhoneLink.startPairing()
        }
        Repeater {
            model: page.devices
            SettingsRow {
                required property var modelData
                required property int index
                row: index === 0 ? "pair" : ""
                iconName: "smartphone"
                title: modelData.name
                text: [modelData.connected ? (modelData.via === "tailnet" ? "Connected over Tailscale" : "Connected") : "Not connected",
                    modelData.battery !== null && modelData.battery !== undefined ? modelData.battery + "% battery" : "",
                    "key " + modelData.short].filter(t => t).join(" · ")
                Button { visible: modelData.connected; iconName: "bell"; text: "Ring"; onClicked: PhoneLink.ring() }
                IconButton {
                    id: drop
                    iconName: "trash-2"
                    Accessible.name: "Forget " + modelData.name
                    onClicked: {
                        // Kept by itself: the row may be gone from the list before the answer
                        const key = modelData.fingerprint
                        page.confirm({
                            title: "Forget " + modelData.name + "?",
                            text: "The phone can no longer reach this desktop. To use it again it has to be paired again.",
                            accept: "Forget"
                        }, () => PhoneLink.forget(key))
                    }
                    ToolTip { text: "Forget"; visible: drop.hovered }
                }
            }
        }
        SettingsEmpty {
            visible: page.devices.length === 0 && !page.pairing
            iconName: "smartphone"
            standsFor: PhoneLink.running ? ["pair", "notices"] : ["pair", "notices", "macros"]
            title: PhoneLink.running ? "No phone paired" : "The link service is not running"
            text: PhoneLink.running
                ? "The Strix app shares files, links and the clipboard with this desktop and controls it from the sofa, at home and over Tailscale."
                : "It starts with the session. Log out and in again to start it."
            action: PhoneLink.running ? "Pair a phone" : ""
            primary: true
            onTriggered: PhoneLink.startPairing()
        }
        // The code to scan
        Item {
            readonly property string row: "pair"
            function flash() {}
            visible: page.pairing !== null
            width: parent.width
            height: visible ? code.height + 2 * Theme.space5 : 0
            Column {
                id: code
                anchors.centerIn: parent
                width: parent.width - 2 * Theme.space5
                spacing: Theme.space3
                Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; textStyle: "label"; text: "Scan this with the Strix app" }
                PairCode { anchors.horizontalCenter: parent.horizontalCenter; rows: page.pairing ? page.pairing.rows : [] }
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    textStyle: "caption"
                    color: Theme.textMuted
                    text: "Good for five minutes. The app shows the key of this desktop: " + PhoneLink.status.fingerprint
                }
                Button { anchors.horizontalCenter: parent.horizontalCenter; text: "Cancel"; variant: "quiet"; onClicked: PhoneLink.stopPairing() }
            }
        }
    }

    SettingsGroup {
        title: "Tell the phone"
        visible: page.devices.length > 0
        Repeater {
            model: page.kinds
            SettingsSwitch {
                required property var modelData
                required property int index
                row: index === 0 ? "notices" : ""
                title: modelData.title
                text: modelData.text
                checked: page.notices[modelData.kind] !== false
                fixed: !PhoneLink.running
                onToggled: on => PhoneLink.call("notices.set", { kind: modelData.kind, on: on }, result => page.notices = result)
            }
        }
    }

    SettingsGroup {
        title: "Macro keys"
        visible: PhoneLink.running
        Item {
            readonly property string row: "macros"
            function flash() {}
            width: parent.width
            height: macros.height + 2 * Theme.space4
            PhoneMacros {
                id: macros
                x: Theme.space4
                y: Theme.space4
                width: parent.width - 2 * x
            }
        }
    }
}
