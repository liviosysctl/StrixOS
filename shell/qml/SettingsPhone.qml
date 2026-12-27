// Settings › Phone: the phones paired with this desktop, and pairing a new one with the QR code of
// the link service (packages/link): it holds this desktop's key, a one-time token and its addresses
// and is good for five minutes. Then whether it opens the lock screen (PhoneUnlock), what it is told,
// whether it is asked in the evening, and its macro keys (PhoneMacros).
import QtQuick
import Strix

SettingsPage {
    id: page

    readonly property var pairing: PhoneLink.status.pairing || null
    readonly property var devices: PhoneLink.devices || []
    /// Each kind of notice with whether it goes to the phone: { command: true, ... }
    property var notices: ({})
    readonly property var kinds: [
        { kind: "command", title: "A long command has ended", text: "One that ran for a minute or more, while nobody was looking" },
        { kind: "desktop", title: "Notifications while locked", text: "" },
        { kind: "login", title: "Logins over SSH", text: "With where they come from" },
        { kind: "update", title: "The end of an update", text: "" },
        { kind: "warning", title: "Warnings", text: "A disk that is nearly full, a processor that runs hot" }
    ]

    // The code goes away with the page, and so does setting up; what the service keeps is read when
    // it comes
    onActiveChanged: {
        if (!active && page.pairing) PhoneLink.stopPairing()
        if (!active) unlock.giveUp()
        if (active && PhoneLink.running) {
            PhoneLink.refresh()
            PhoneLink.call("notices", {}, result => page.notices = result)
            macros.load()
        }
    }

    SettingsGroup {
        title: page.devices.length > 0 || page.pairing ? "Phones" : ""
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
                readonly property string charge: modelData.battery !== null && modelData.battery !== undefined ? modelData.battery + "% battery" : ""
                title: modelData.name
                // The key is what the phone shows too: whoever doubts compares the two
                text: modelData.short ? "Key " + modelData.short : ""
                value: !modelData.connected ? "Not connected" : modelData.via === "tailnet" ? "Over Tailscale" : charge || "Connected"
                Button { visible: modelData.connected; iconName: "bell"; text: "Ring"; onClicked: PhoneLink.ring() }
                SettingsBin {
                    text: "Forget"
                    what: modelData.name
                    onClicked: {
                        // Kept by itself: the row may be gone from the list before the answer
                        const key = modelData.fingerprint
                        page.confirm({
                            title: "Forget " + modelData.name + "?",
                            text: "The phone can no longer reach this desktop. To use it again it has to be paired again.",
                            accept: "Forget"
                        }, () => PhoneLink.forget(key))
                    }
                }
            }
        }
        BlankPage {
            visible: page.devices.length === 0 && !page.pairing
            standsFor: PhoneLink.running ? ["pair", "notices"] : ["pair", "notices", "macros"]
            title: PhoneLink.running ? "No phone paired" : "The link service is not running"
            text: PhoneLink.running
                ? "With the Strix app on it, the phone shares files, links and the clipboard with this desktop and can control it."
                : "It starts with the session. Log out and in again to start it."
            action: PhoneLink.running ? "Pair a phone" : ""
            effect: "orbit"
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
                width: parent.width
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

    PhoneUnlock {
        id: unlock
        visible: page.devices.length > 0 && !page.pairing && unlock.stands !== null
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
        title: "In the evening"
        visible: page.devices.length > 0
        SettingsRow {
            row: "evening"
            title: "Ask whether to turn off"
            text: "Once, on the phone, when this desktop is still on and nobody was there for half an hour"
            SettingsChoice {
                // The hour that is set stands among the usual ones
                readonly property var from: PhoneLink.evening.from
                readonly property var hours: [21, 22, 23, 0, 1].includes(from) || from === null ? [21, 22, 23, 0, 1] : [from, 21, 22, 23, 0, 1]
                model: ["Off"].concat(hours.map(h => "From " + String(h).padStart(2, "0") + ":00"))
                currentIndex: from === null ? 0 : hours.indexOf(from) + 1
                enabled: PhoneLink.running
                onTaken: index => PhoneLink.askFrom(index === 0 ? null : hours[index - 1])
            }
        }
    }

    SettingsGroup {
        title: "Macro keys"
        note: "On the phone they are under Remote › Macros, those of the app in front first."
        visible: PhoneLink.running
        Item {
            readonly property string row: "macros"
            function flash() {}
            width: parent.width
            height: macros.height + Theme.space3
            PhoneMacros {
                id: macros
                y: Theme.space3
                width: parent.width
            }
        }
    }
}
