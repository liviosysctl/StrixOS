// A clock face with hands. Beside or under it, where there is room, the day.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    property bool seconds: false
    property string zone: ""

    SystemClock { id: clock; enabled: widget.live; precision: widget.seconds ? SystemClock.Seconds : SystemClock.Minutes }
    Use { of: Zones; when: widget.live && widget.zone !== "" }
    onZoneChanged: if (zone !== "") Zones.need([zone])
    readonly property var now: zone === "" ? clock.date : Zones.timeIn(zone, clock.date) || clock.date

    Face {
        id: face
        readonly property real size: Math.min(parent.width, parent.height, widget.wide ? parent.height : 9999)
        width: size
        height: size
        anchors.horizontalCenter: widget.wide ? undefined : parent.horizontalCenter
        anchors.verticalCenter: widget.large ? parent.verticalCenter : undefined
        now: widget.now
        seconds: widget.seconds
    }
    // The day: beside the dial as the figures of the neighbours stand, under it large
    Item {
        visible: widget.wide
        anchors.right: parent.right
        width: parent.width - face.width - Theme.space5
        height: parent.height
        Reading { width: parent.width; caption: widget.zone !== "" ? Zones.city(widget.zone) : Words.DAYS[widget.now.getDay()]; value: String(widget.now.getDate()) }
        Label { anchors.bottom: parent.bottom; width: parent.width; elide: Text.ElideRight; text: Words.MONTHS[widget.now.getMonth()] + ", week " + Words.week(widget.now); textStyle: "caption"; color: Theme.textMuted }
    }
    Item {
        visible: widget.tall
        anchors.bottom: parent.bottom
        width: parent.width
        height: parent.height - face.height - Theme.space5
        Label { width: parent.width; elide: Text.ElideRight; text: Words.DAYS[widget.now.getDay()]; textStyle: "caption"; color: Theme.textMuted }
        Figure { y: Math.round(parent.height / 2 - middle); textStyle: "clock"; pixelSize: 92; value: String(widget.now.getDate()) }
        Label { anchors.bottom: parent.bottom; width: parent.width; elide: Text.ElideRight; text: widget.zone !== "" ? Zones.city(widget.zone) : Words.MONTHS[widget.now.getMonth()]; textStyle: "caption"; color: Theme.textMuted }
    }
}
