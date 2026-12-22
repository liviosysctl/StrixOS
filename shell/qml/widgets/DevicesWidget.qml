// How full the wireless things are: what the system knows from UPower (mice, keyboards, headsets,
// controllers), from Bluetooth, and the phone that is paired with Strix. The emptiest comes first.
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Strix
import qs
import qs.widgets.parts
import "read/words.js" as Words

DeskWidget {
    id: widget

    opens: "Open the Bluetooth settings"
    onOpened: Quickshell.execDetached(["strix-settings", "bluetooth"])

    readonly property var signs: ({
        [UPowerDeviceType.Mouse]: "mouse", [UPowerDeviceType.Touchpad]: "mouse", [UPowerDeviceType.Keyboard]: "keyboard", [UPowerDeviceType.Phone]: "smartphone",
        [UPowerDeviceType.Headset]: "headphones", [UPowerDeviceType.Headphones]: "headphones", [UPowerDeviceType.Speakers]: "speaker", [UPowerDeviceType.GamingInput]: "gamepad-2"
    })
    readonly property var example: [{ name: "Mouse", icon: "mouse", share: 0.64, charging: false }, { name: "Headphones", icon: "headphones", share: 0.31, charging: false }, { name: "Controller", icon: "gamepad-2", share: 0.88, charging: true }]
    readonly property var list: {
        const out = [], seen = {}
        const add = (name, icon, share, charging) => {
            const k = name.toLowerCase()
            if (seen[k] || !(share >= 0)) return
            seen[k] = true
            out.push({ name: name, icon: icon, share: share, charging: charging })
        }
        for (const d of UPower.devices.values) {
            if (d.isLaptopBattery || d.powerSupply || !d.isPresent) continue
            add(d.model || "Device", widget.signs[d.type] || "bluetooth", d.percentage, d.state === UPowerDeviceState.Charging)
        }
        for (const d of Bluetooth.devices.values) if (d.connected && d.batteryAvailable) add(d.name, "bluetooth", d.battery, false)
        const phone = PhoneLink.phone
        if (phone && phone.battery !== null && phone.battery !== undefined) add(phone.name, "smartphone", phone.battery / 100, phone.charging === true)
        out.sort((a, b) => a.share - b.share)
        return out.length || !widget.preview ? out : widget.example
    }
    readonly property var first: list[0] || null

    Nothing {
        visible: widget.list.length === 0
        iconName: "mouse"
        title: "Nothing wireless"
        text: widget.small ? "" : "No connected device tells how full it is. Many mice and keyboards with a receiver of their own keep it to themselves."
    }
    /// One answer: the emptiest in a small one, or the only one there is
    readonly property bool single: small || list.length === 1

    Item {
        visible: widget.single && !!widget.first
        anchors.fill: parent
        Reading { width: parent.width; caption: widget.first ? widget.first.name : ""; value: widget.first ? Words.percent(widget.first.share) : ""; unit: "%" }
        Store {
            anchors.bottom: parent.bottom
            width: parent.width
            high: 2
            value: widget.first ? widget.first.share : 0
            warned: !!widget.first && widget.first.share <= 0.15 && !widget.first.charging
            note: warned ? "Charge it soon" : widget.first && widget.first.charging ? "Charging" : widget.list.length > 1 ? "Emptiest of " + widget.list.length : "Enough"
        }
    }
    Column {
        id: lines
        visible: !widget.single && widget.list.length > 0
        anchors.fill: parent
        readonly property int most: Math.max(1, Math.floor((height + 8) / 36))
        readonly property int count: Math.min(most, widget.list.length + (widget.wide ? 0 : 1))
        spacing: Math.min(widget.wide ? Theme.space3 : 20, (height - count * 28) / Math.max(1, count - 1))
        Label { visible: !widget.wide; text: "Batteries"; textStyle: "caption"; color: Theme.textMuted }
        Repeater {
            model: widget.list.slice(0, lines.most - (widget.wide ? 0 : 1))
            Entry {
                required property var modelData
                width: lines.width
                height: 28
                iconName: widget.tall ? "" : modelData.icon
                text: modelData.name
                detail: widget.tall ? "" : modelData.charging ? "Charging" : modelData.share <= 0.15 ? "Low" : ""
                value: Words.percent(modelData.share) + " %"
                valueColor: Theme.text
                share: modelData.share
            }
        }
    }
}
