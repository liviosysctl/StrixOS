// The ways of the sun through the year with that of today, and the moon tonight, worked out on this machine
// (read/sky.js, heaven.js) for the city of its time zone or another one; nothing is asked over the network.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words
import "read/sky.js" as Sky
import "../heaven.js" as Heaven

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

    // One looks towards the noon sun: south, or north where it stands there
    readonly property bool south: place.lat < 0
    function point(body) { return Qt.point(((body.az - (south ? 0 : 180) + 540) % 360 + 360) % 360, body.alt) }
    /// The way of the sun over the day that begins at `midnight` (UTC), from east to west
    function wayOf(midnight) {
        const way = []
        for (let q = 0; q <= 72; q++) way.push(point(Heaven.heaven(midnight + q * 1200000, place.lat, place.lon).sun))
        return way.sort((a, b) => a.x - b.x)
    }
    /// From the longest night to the longest day, two weeks apart: the other half of the year runs the same ways
    readonly property var weeks: { const out = []; if (spot) for (let n = 0; n <= 13; n++) out.push(wayOf(Date.UTC(2026, 5, 21) - n * 14 * 86400000)); return out }
    readonly property int date: now.getDate()
    readonly property var today: { void date; return spot ? wayOf(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()) - place.lon * 240000) : [] }
    readonly property var over: Heaven.heaven(clock.date.getTime(), place.lat, place.lon)
    readonly property bool day_: over.sun.alt > 0

    component Path: SunArcs {
        days: widget.weeks
        today: widget.today
        stands: widget.point(widget.day_ ? widget.over.sun : widget.over.moon)
        full: widget.day_ ? 1 : widget.over.moon.lit
        lean: widget.day_ ? Math.PI + 0.45 : widget.over.moon.edge - Math.PI / 2
        high: 90 - Math.abs(widget.place.lat) + 23.5
        words: widget.light
    }
    component Ends: Item {
        id: ends_
        property var arcs
        height: 16
        // Each time stands under the point where the sun crosses the horizon
        function under(date, w) { return date ? Math.round(Math.max(0, Math.min(width - w, arcs.px(widget.point(Heaven.heaven(date.getTime() - widget.shift, widget.place.lat, widget.place.lon).sun).x) - w / 2))) : 0 }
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
    // The sun: what comes next, and its ways. Wide they stand beside one another
    Reading { id: said; visible: !!widget.spot; width: widget.wide ? 132 : parent.width; caption: widget.what; value: widget.next; detail: widget.large ? widget.light : "" }
    Item {
        id: day
        visible: !!widget.spot
        anchors.right: parent.right
        y: widget.wide ? 0 : said.height + Theme.space2
        width: widget.wide ? parent.width - said.width - Theme.space4 : parent.width
        height: (widget.tall ? parent.height - 124 - Theme.space5 : widget.large ? parent.height - 72 - Theme.space5 : parent.height) - y
        Path { id: arcs; width: parent.width; height: parent.height - 16 - Theme.space1 }
        Ends { arcs: arcs; anchors.bottom: parent.bottom; width: parent.width }
    }
    // The moon, as it stands in the sky: in the north its light grows from the right
    Item {
        visible: !widget.small && !!widget.spot
        anchors.bottom: parent.bottom
        width: widget.wide ? said.width : parent.width
        height: widget.wide ? 44 : widget.tall ? 124 : 72
        Phase {
            id: disc
            width: 72
            height: width
            visible: !widget.wide
            full: widget.moon.light
            lean: (widget.moon.phase < 0.5) !== widget.south ? 0 : Math.PI
            glow: 0.5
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
