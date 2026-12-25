// The battery: how full, how long it lasts, and how the machine uses its power. A PC without one
// shows its power profile alone.
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Strix
import qs.widgets.parts
import "read/words.js" as Words

DeskWidget {
    id: widget

    readonly property var battery: UPower.displayDevice
    readonly property bool has: !!battery && battery.isLaptopBattery && battery.isPresent
    readonly property real share: has ? battery.percentage : 0
    readonly property bool charging: has && (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.PendingCharge)
    readonly property bool full: has && battery.state === UPowerDeviceState.FullyCharged
    readonly property bool low: has && !charging && !full && share <= 0.15
    readonly property string words: full ? "Full" : charging ? (battery.timeToFull > 0 ? "Full in " + Words.span(battery.timeToFull) : "Charging") : has && battery.timeToEmpty > 0 ? Words.span(battery.timeToEmpty) + " left" : "On battery"

    readonly property var profiles: PowerProfiles.hasPerformanceProfile ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance] : [PowerProfile.PowerSaver, PowerProfile.Balanced]
    readonly property var names: ({ [PowerProfile.PowerSaver]: "Saver", [PowerProfile.Balanced]: "Balanced", [PowerProfile.Performance]: "Performance" })
    readonly property var says: ({ [PowerProfile.PowerSaver]: "Quiet and cool, and slower", [PowerProfile.Balanced]: "Fast when it needs to be", [PowerProfile.Performance]: "As fast as it can" })

    component Profile: Segmented {
        model: widget.profiles.map(p => widget.names[p])
        Binding on currentIndex { value: Math.max(0, widget.profiles.indexOf(PowerProfiles.profile)); restoreMode: Binding.RestoreNone }
        onActivated: index => PowerProfiles.profile = widget.profiles[index]
    }
    // Where the three words do not fit beside one another
    component Lines: Column {
        id: lines
        Repeater {
            model: widget.profiles
            ListRow {
                required property var modelData
                x: -Theme.space2
                width: lines.width + 2 * Theme.space2
                text: widget.names[modelData]
                detail: widget.large ? widget.says[modelData] : ""
                selected: PowerProfiles.profile === modelData
                onClicked: PowerProfiles.profile = modelData
            }
        }
    }

    // With a battery
    Item {
        visible: widget.has
        anchors.fill: parent
        Reading { id: head; width: widget.cols > 3 ? parent.width / 2 : parent.width; caption: widget.low ? "Battery is low" : widget.charging ? "Charging" : widget.full ? "Plugged in" : "Battery"; value: Words.percent(widget.share); unit: "%" }
        Charge {
            anchors.right: parent.right
            y: widget.cols > 3 ? 0 : widget.tall ? 80 : 72
            visible: widget.cols !== 3
            width: widget.cols > 3 ? 104 : parent.width
            height: widget.cols > 3 ? 40 : widget.tall ? 56 : 36
            value: widget.share
            charging: widget.charging
        }
        Label { x: widget.cols > 3 ? parent.width - width : 0; y: widget.cols > 3 ? 48 : widget.wide ? 68 : widget.tall ? 144 : 120; text: widget.words; textStyle: "caption"; color: Theme.textMuted }
        Profile { visible: widget.wide && widget.cols > 3; anchors.bottom: parent.bottom }
        Label { visible: !widget.wide && !widget.small; anchors { bottom: ways.top; bottomMargin: Theme.space1 } text: "Power profile"; textStyle: "caption"; color: Theme.textMuted }
        Lines { id: ways; visible: !widget.wide && !widget.small; anchors.bottom: parent.bottom; width: parent.width }
        Store { visible: widget.wide && widget.cols === 3; anchors.bottom: parent.bottom; width: parent.width; high: 2; value: widget.share }
    }
    // Without: the profile is the answer
    Item {
        visible: !widget.has
        anchors.fill: parent
        Reading { visible: widget.wide || widget.large; width: parent.width; caption: "Power profile"; value: widget.names[PowerProfiles.profile] || ""; textStyle: "title-lg" }
        Label { visible: widget.wide && widget.cols > 3; x: parent.width - width; y: 38; text: widget.says[PowerProfiles.profile] || ""; textStyle: "caption"; color: Theme.textMuted }
        Profile { visible: widget.wide && widget.cols > 3; anchors.bottom: parent.bottom }
        Label { visible: widget.wide && widget.cols === 3; anchors.bottom: parent.bottom; text: widget.says[PowerProfiles.profile] || ""; textStyle: "caption"; color: Theme.textMuted }
        Label { visible: widget.cols < 3; text: "Power profile"; textStyle: "caption"; color: Theme.textMuted }
        Lines { visible: widget.small; anchors.bottom: parent.bottom; width: parent.width }
        Column {
            visible: widget.tall
            y: 20
            width: parent.width
            spacing: Theme.space2
            Label { width: parent.width; text: widget.names[PowerProfiles.profile] || ""; textStyle: "title-lg"; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20 }
            Label { width: parent.width; wrapMode: Text.Wrap; text: widget.says[PowerProfiles.profile] || ""; textStyle: "caption"; color: Theme.textMuted }
        }
        Lines { visible: widget.tall || widget.large; anchors.bottom: parent.bottom; width: parent.width }
    }
}
