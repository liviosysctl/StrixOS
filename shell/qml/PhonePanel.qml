// The phone in a quick panel: whether it is there, its battery, ring it, send it the clipboard,
// the files on their way, the inbox, and the way to Settings › Phone. Without a phone it pairs
// one here: the code to scan shows in the panel until the phone took it, the panel closed or
// five minutes passed. The inbox is what the phone left for this desktop, also while it was off:
// a click opens a link or a file and copies a note; what is new counts until the panel was
// closed once.
import QtQuick
import Strix

QuickPanel {
    id: root

    readonly property var phone: PhoneLink.phone
    /// The ids that are being removed: not shown, and really gone once the line under them is
    property var going: []
    readonly property var inbox: (PhoneLink.inbox.items || []).filter(i => root.going.indexOf(i.id) < 0)

    /// The code to scan, while a phone is being paired
    readonly property var pairing: PhoneLink.status.pairing || null
    onVisibleChanged: if (!visible) {
        PhoneLink.inboxSeen()
        if (root.pairing) PhoneLink.stopPairing()
    }

    /// Takes some of the inbox away, for good once nobody wants it back
    function remove(ids, text, done) {
        Sounds.play("remove")
        undo.offer(text, () => root.going = root.going.filter(id => ids.indexOf(id) < 0), done)
        root.going = root.going.concat(ids)
    }

    /// "now", "12 min", "3 h", "2 d": how long ago, from seconds since 1970
    function ago(at) {
        const minutes = Math.max(0, Math.round((Date.now() / 1000 - at) / 60))
        return minutes < 1 ? "now" : minutes < 60 ? minutes + " min" : minutes < 1440 ? Math.round(minutes / 60) + " h" : Math.round(minutes / 1440) + " d"
    }

    /// The phone says how full its battery is
    readonly property bool gauged: root.phone !== null && root.phone.battery !== null && root.phone.battery !== undefined
    reading: root.gauged ? String(root.phone.battery) : root.phone !== null ? "Linked" : "Away"
    unit: root.gauged ? "%" : ""
    caption: root.gauged && root.phone.charging ? "Phone, charging" : "Phone"

    /// The desktop turns off by itself this evening: after what
    readonly property var plan: PhoneLink.evening.plan
    readonly property string leaving: root.plan?.state !== "waits" ? ""
        : root.plan.why === "backup" ? "Off after the backup"
        : root.plan.why === "update" ? "Off after the update"
        : root.plan.why === "terminal" ? "Off after the terminal" : "Off a little later"

    // The code goes before the panel does
    StepBack { when: root.visible && root.pairing !== null; onTaken: PhoneLink.stopPairing() }

    QuickHint {
        visible: root.phone === null && (!PhoneLink.running || PhoneLink.devices.length === 0)
        text: PhoneLink.running ? "No phone is paired" : "The link service is not running"
    }
    // Pairing, when no phone is there
    ListRow {
        visible: root.phone === null && PhoneLink.running
        width: parent.width
        iconName: root.pairing ? "x" : "smartphone"
        text: root.pairing ? "Stop pairing" : "Pair a phone"
        onClicked: root.pairing ? PhoneLink.stopPairing() : PhoneLink.startPairing()
    }
    Item {
        visible: root.pairing !== null
        width: parent.width
        height: code.height + Theme.space2
        PairCode {
            id: code
            anchors.horizontalCenter: parent.horizontalCenter
            // The code brings its own quiet margin of Theme.space5 on each side
            edge: parent.width - 2 * (Theme.space5 + Theme.space2)
            rows: root.pairing ? root.pairing.rows : []
        }
    }
    QuickHint {
        visible: root.pairing !== null
        text: "Scan it with the Strix app within five minutes"
    }
    ListRow {
        visible: root.phone !== null
        width: parent.width
        iconName: "smartphone"
        text: root.phone ? root.phone.name : ""
        detail: root.phone ? (root.phone.via === "tailnet" ? "Over Tailscale" : "On this network") : ""
    }
    // What was agreed on the phone in the evening; a press takes it back
    ListRow {
        visible: root.leaving !== ""
        width: parent.width
        iconName: "power"
        text: root.leaving
        detail: "Cancel"
        onClicked: PhoneLink.keepOn()
    }
    // Live as long as the phone sends; it is ended on the phone
    ListRow {
        visible: PhoneLink.microphone
        width: parent.width
        iconName: "mic"
        text: "The phone is the microphone"
        detail: "Phone microphone, among the sources"
    }
    ListRow {
        visible: root.phone !== null
        width: parent.width
        iconName: "bell"
        text: "Ring the phone"
        onClicked: PhoneLink.ring()
    }
    ListRow {
        visible: root.phone !== null
        width: parent.width
        iconName: "clipboard"
        text: "Send the clipboard"
        onClicked: PhoneLink.sendClipboard()
    }
    Repeater {
        model: PhoneLink.transfers.slice(0, 3)
        ListRow {
            required property var modelData
            width: parent.width
            iconName: modelData.direction === "in" ? "download" : "arrow-up"
            text: modelData.name || ""
            detail: modelData.state === "running" && modelData.size > 0 ? Math.round(100 * modelData.done / modelData.size) + "%"
                : modelData.state === "done" ? "In Downloads"
                : modelData.state === "delivered" ? "Delivered"
                : modelData.state === "sent" ? "Sent"
                : modelData.state === "failed" ? "Failed" : ""
        }
    }
    Label {
        visible: root.inbox.length > 0
        x: Theme.space2
        height: Theme.control
        verticalAlignment: Text.AlignVCenter
        textStyle: "heading"
        color: Theme.textMuted
        text: "Inbox"
    }
    Repeater {
        model: root.inbox.slice(0, 6)
        Item {
            id: entry
            required property var modelData
            width: parent.width
            height: Theme.control
            ListRow {
                anchors.left: parent.left
                anchors.right: remove.left
                iconName: entry.modelData.kind === "link" ? "globe" : entry.modelData.kind === "file" ? "file" : "type"
                text: entry.modelData.text
                detail: root.ago(entry.modelData.at)
                selected: entry.modelData.new
                onClicked: PhoneLink.inboxUse(entry.modelData)
            }
            IconButton {
                id: remove
                anchors.right: parent.right
                width: Theme.control
                height: Theme.control
                iconName: "x"
                Accessible.name: "Remove " + entry.modelData.text
                onClicked: {
                    const id = entry.modelData.id
                    root.remove([id], "Removed " + undo.title(entry.modelData.text), () => PhoneLink.inboxRemove(id))
                }
                Hint { of: remove; text: "Remove" }
            }
        }
    }
    ListRow {
        visible: root.inbox.length > 6
        width: parent.width
        iconName: "trash-2"
        text: "Clear the inbox"
        detail: root.inbox.length + " items"
        onClicked: root.remove(root.inbox.map(i => i.id), "Inbox cleared", () => PhoneLink.inboxClear())
    }
    UndoLine { id: undo; width: parent.width; active: root.visible }
    ListRow { width: parent.width; iconName: "settings"; text: "Phone settings"; onClicked: root.settings("phone") }
}
