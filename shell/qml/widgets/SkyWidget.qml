// The sun today and the moon tonight, worked out on this machine (read/sky.js) for the city of its
// time zone or another one; nothing is asked over the network.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words
import "read/sky.js" as Sky

DeskWidget {
    id: widget

    property string zone: ""

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }
    Use { of: Zones; when: widget.live }
    onZoneChanged: if (zone !== "") Zones.need([zone])
    readonly property var spot: Zones.place(zone !== "" ? zone : Zones.here)
    readonly property var place: spot || { city: "", lat: 0, lon: 0 }
    /// The zone of this machine names no place ("Etc/UTC")
    readonly property bool lost: !spot && Zones.places.length > 0 && (zone !== "" || Zones.here !== "")
    /// The clock at the place: its hours are shown, as one there would read them
    readonly property var now: zone === "" ? clock.date : Zones.timeIn(zone, clock.date) || clock.date
    readonly property real shift: now.getTime() - clock.date.getTime()
    readonly property var sun: Sky.sun(now, place.lat, place.lon)
    readonly property var moon: Sky.moon(clock.date)
    function at(date) { return date ? new Date(date.getTime() + shift) : null }
    function share(date) { return (date.getHours() * 60 + date.getMinutes()) / 1440 }
    readonly property var rise: at(sun.rise)
    readonly property var set: at(sun.set)
    readonly property bool up: sun.up || (!!rise && now >= rise && now < set)
    readonly property string next: sun.up ? "All day" : sun.down ? "Not today" : now < rise ? Words.clock(rise) : now < set ? Words.clock(set) : Words.clock(at(Sky.sun(new Date(now.getTime() + 86400000), place.lat, place.lon).rise) || now)
    readonly property string what: sun.up || sun.down ? "Sun" : up ? "Sunset" : now >= set ? "Sunrise tomorrow" : "Sunrise"
    readonly property string light: sun.up ? "24 h of light" : sun.down ? "No light today" : Words.span((set - rise) / 1000) + " of light"
    readonly property var full: Sky.nextPhase(clock.date, 0.5)
    readonly property string fullIn: { const n = Words.daysTo(clock.date, full); return n === 0 ? "Full tonight" : n === 1 ? "Full tomorrow" : "Full in " + n + " days" }

    component Path: SunPath {
        rise: widget.rise ? widget.share(widget.rise) : widget.sun.up ? 0.01 : 0.49
        set: widget.set ? widget.share(widget.set) : widget.sun.up ? 0.99 : 0.51
        now: widget.share(widget.now)
    }
    component Ends: Item {
        height: 16
        id: ends_
        // Each time stands under the point where the sun crosses the horizon
        function under(date, w) { return date ? Math.round(Math.max(0, Math.min(width - w, widget.share(date) * width - w / 2))) : 0 }
        Label { x: ends_.under(widget.rise, width); text: widget.rise ? Words.clock(widget.rise) : ""; textStyle: "caption"; color: Theme.textMuted }
        Label { x: ends_.under(widget.set, width); text: widget.set ? Words.clock(widget.set) : ""; textStyle: "caption"; color: Theme.textMuted }
    }

    Nothing {
        visible: widget.lost
        iconName: "sunrise"
        title: "Which place?"
        text: widget.small ? "" : "The time zone of this PC names no city to work the sun out for."
        action: "Choose a city"
        onTriggered: widget.setup()
    }
    // The sun: what comes next, its way and both ends of the day
    Item {
        id: day
        visible: !!widget.spot
        width: widget.wide ? (parent.width - Theme.space5) * 0.56 : parent.width
        height: widget.tall ? parent.height - 128 - Theme.space4 : widget.large ? parent.height - 88 - Theme.space5 : parent.height
        Reading { id: said; width: parent.width; caption: widget.what; value: widget.next; detail: widget.large ? widget.light : ""; textStyle: "emblem" }
        Path { anchors { bottom: ends.top; bottomMargin: 2 } width: parent.width; height: parent.height - said.height - 16 - 6 }
        Ends { id: ends; anchors.bottom: parent.bottom; width: parent.width }
    }
    // The moon
    Item {
        visible: !widget.small && !!widget.spot
        anchors { right: parent.right; bottom: parent.bottom }
        width: widget.wide ? parent.width - day.width - Theme.space5 : parent.width
        height: widget.wide ? parent.height : widget.tall ? 128 : 88
        Moon {
            id: disc
            width: widget.wide ? 64 : widget.tall ? 72 : 88
            height: width
            y: widget.wide ? 4 : 0
            phase: widget.moon.phase
            south: widget.place.lat < 0
        }
        Column {
            x: widget.large ? disc.width + Theme.space4 : 0
            anchors.bottom: widget.large ? undefined : parent.bottom
            anchors.verticalCenter: widget.large ? disc.verticalCenter : undefined
            width: parent.width - x
            Label { width: parent.width; elide: Text.ElideRight; text: Sky.moonName(widget.moon.phase); textStyle: "body" }
            Label { width: parent.width; elide: Text.ElideRight; text: widget.fullIn; textStyle: "caption"; color: Theme.textMuted }
        }
    }
}
