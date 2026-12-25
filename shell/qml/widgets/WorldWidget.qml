// The time in other places: how late it is there, how far ahead or behind, and by the sign whether
// it is day or night.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    property var zones: ["America/New_York", "Europe/London", "Asia/Tokyo", "Australia/Sydney"]

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }
    Use { of: Zones; when: widget.live }
    onZonesChanged: Zones.need(zones || [])
    Component.onCompleted: Zones.need(zones || [])

    readonly property int most: small ? 1 : wide ? Math.max(2, cols - 1) : Math.floor((rows * 88 - 8 - 32) / 52)
    readonly property var shown: (zones || []).slice(0, most).map(z => {
        const at = Zones.timeIn(z, clock.date)
        const ahead = at ? Math.round((at.getTime() - clock.date.getTime()) / 60000) : 0, hours = Math.floor(Math.abs(ahead) / 60), rest = Math.abs(ahead) % 60
        const days = at ? Words.daysTo(clock.date, at) : 0
        return {
            city: Zones.city(z), time: at ? Words.clock(at) : "–", night: at ? at.getHours() < 6 || at.getHours() >= 20 : false,
            // A real minus sign, and halves as the clocks there have them
            ahead: ahead === 0 ? "Same time" : (ahead > 0 ? "+" : "−") + hours + (rest ? ":" + String(rest).padStart(2, "0") : "") + " h",
            day: days > 0 ? "tomorrow" : days < 0 ? "yesterday" : ""
        }
    })

    Nothing {
        visible: widget.shown.length === 0
        iconName: "globe"
        title: "No city yet"
        action: "Choose cities"
        onTriggered: widget.setup()
    }

    // Small and wide: a column for each
    Row {
        visible: widget.small || widget.wide
        anchors.fill: parent
        spacing: Theme.space4
        Repeater {
            model: widget.small || widget.wide ? widget.shown : []
            Item {
                id: place
                required property var modelData
                width: (parent.width - (widget.shown.length - 1) * Theme.space4) / widget.shown.length
                height: parent.height
                Label { width: parent.width; elide: Text.ElideRight; text: place.modelData.city; textStyle: "caption"; color: Theme.textMuted }
                Figure { y: 20; width: parent.width; value: place.modelData.time; pixelSize: Math.min(44, Math.floor(parent.width / 1.9)) ; textStyle: "emblem" }
                Glyph { anchors { bottom: foot.top; bottomMargin: Theme.space2 } name: place.modelData.night ? "moon" : "sun"; size: 16; color: Theme.textMuted }
                Label { id: foot; anchors.bottom: parent.bottom; width: parent.width; elide: Text.ElideRight; text: place.modelData.day !== "" && width > 90 ? place.modelData.ahead + ", " + place.modelData.day : place.modelData.ahead; textStyle: "caption"; color: Theme.textMuted }
            }
        }
    }
    // Tall and large: a line for each
    Column {
        visible: widget.tall || widget.large
        anchors.fill: parent
        Repeater {
            model: widget.tall || widget.large ? widget.shown : []
            Item {
                id: line
                required property var modelData
                required property int index
                width: parent.width
                height: Math.min(80, parent.height / widget.shown.length)
                Rectangle { visible: line.index > 0; width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.14) }
                Label { y: parent.height / 2 - 18; width: parent.width - time.width - Theme.space2; elide: Text.ElideRight; text: line.modelData.city; textStyle: "body" }
                Label { y: parent.height / 2 + 1; width: parent.width - time.width - Theme.space2; elide: Text.ElideRight; text: line.modelData.ahead + (line.modelData.day !== "" && widget.large ? ", " + line.modelData.day : ""); textStyle: "caption"; color: Theme.textMuted }
                Glyph { visible: widget.large; anchors { right: parent.right; rightMargin: Theme.space8 + Theme.space5; verticalCenter: parent.verticalCenter } name: line.modelData.night ? "moon" : "sun"; size: 16; color: Theme.textMuted }
                Figure { id: time; anchors { right: parent.right; verticalCenter: parent.verticalCenter } value: line.modelData.time; pixelSize: widget.large ? 34 : 26 }
            }
        }
    }
}
