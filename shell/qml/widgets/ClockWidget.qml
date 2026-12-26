// The time, as large as the widget lets it be, and the day under it. Upright the hours stand over
// the minutes; the large one also shows how far the day has come.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    /// A zone of the time zone database ("Asia/Tokyo"), "" for the time here
    property string zone: ""

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }
    Use { of: Zones; when: widget.live && widget.zone !== "" }
    onZoneChanged: if (zone !== "") Zones.need([zone])
    readonly property var now: zone === "" ? clock.date : Zones.timeIn(zone, clock.date) || clock.date
    readonly property string hours: String(now.getHours()).padStart(2, "0")
    readonly property string minutes: String(now.getMinutes()).padStart(2, "0")
    readonly property string day: Words.DAYS[now.getDay()]
    readonly property string date: now.getDate() + " " + Words.MONTHS[now.getMonth()]
    readonly property string where: zone === "" ? day : Zones.city(zone) + ", " + day

    Label { visible: widget.wide; anchors.right: parent.right; text: "Week " + Words.week(widget.now); textStyle: "caption"; color: Theme.textMuted }

    // The figures in the size that fills the width, on whole pixels
    component Time: Figure { textStyle: "clock"; value: widget.hours + ":" + widget.minutes }

    Label { width: parent.width; elide: Text.ElideRight; text: widget.where; textStyle: "caption"; color: Theme.textMuted }

    Time {
        visible: !widget.tall
        readonly property real room: widget.wide ? parent.width * 0.88 : parent.width
        // Five signs are 1.6 times as wide as their size, and 0.82 of it high
        pixelSize: Math.min(widget.large ? 156 : 132, Math.round(room / 1.6), Math.round((parent.height - 64) / 0.82))
        // The ciphers in the middle between the two lines of words
        y: Math.round(widget.large ? 16 + (past.y - Theme.space4 - 32) / 2 - middle : parent.height / 2 - middle)
    }
    component Half: Figure { visible: widget.tall; textStyle: "clock"; pixelSize: Math.min(148, Math.round(parent.width * 1.04)) }
    Half { id: over; y: Math.round(parent.height / 2 - pixelSize * 0.45 - middle); value: widget.hours }
    Half { y: Math.round(parent.height / 2 + pixelSize * 0.45 - middle); value: widget.minutes; color: Theme.textMuted }

    Label {
        id: foot
        anchors.bottom: widget.large ? past.top : parent.bottom
        anchors.bottomMargin: widget.large ? Theme.space4 : 0
        width: parent.width
        elide: Text.ElideRight
        text: widget.date + (!widget.large ? "" : ", week " + Words.week(widget.now))
        textStyle: "caption"
        color: Theme.textMuted
    }

    // The day as it fills up
    Store {
        id: past
        visible: widget.large
        anchors.bottom: parent.bottom
        width: parent.width
        high: 2
        value: (widget.now.getHours() * 60 + widget.now.getMinutes()) / 1440
        note: "0:00"
        aside: "24:00"
    }
}
