// The phone in a quick panel: whether it is there, its battery, ring it, send it the clipboard,
// the files on their way, and the way to Settings › Phone.
import QtQuick
import Strix

QuickPanel {
    id: root

    readonly property var phone: PhoneLink.phone

    title: "Phone"
    corner: Label {
        visible: root.phone !== null && root.phone.battery !== null
        text: root.phone ? (root.phone.charging ? "Charging " : "") + root.phone.battery + "%" : ""
        textStyle: "caption"
        color: Theme.textMuted
    }

    QuickHint {
        visible: root.phone === null
        text: !PhoneLink.running ? "The link service is not running"
            : PhoneLink.devices.length === 0 ? "No phone is paired" : "The phone is not connected"
    }
    ListRow {
        visible: root.phone !== null
        width: parent.width
        iconName: "smartphone"
        text: root.phone ? root.phone.name : ""
        detail: root.phone ? (root.phone.via === "tailnet" ? "Over Tailscale" : "On this network") : ""
        selected: true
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
    ListRow { width: parent.width; iconName: "settings"; text: "Phone settings"; onClicked: root.settings("phone") }
}
