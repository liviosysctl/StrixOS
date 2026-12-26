// The weather at a place: now, the next hours and the week. The place is set in the options; until
// then nothing is asked anywhere (read/Weather.qml says what is asked, and of whom). What is now stands on
// frosted glass with a light behind it, as strong as the sky there is clear; it turns while the pointer is on it.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    /// { name, lat, lon }
    property var place: null
    /// "c" or "f"
    property string unit: "c"

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }
    Use { of: Weather; when: widget.live && widget.key !== "" }
    readonly property string key: place && place.lat !== undefined && !preview ? Weather.key(place.lat, place.lon) : ""
    property string followed: ""
    readonly property string follows: live ? key : ""
    onFollowsChanged: track()
    Component.onCompleted: track()
    Component.onDestruction: Weather.leave(followed)
    function track() {
        if (followed === follows) return
        Weather.leave(followed)
        followed = follows
        Weather.follow(followed)
    }

    // What the shelf shows before there is a place: a day in December
    readonly property var example: {
        const now = Date.now(), hour = 3600000, today = new Date(); today.setHours(0, 0, 0, 0)
        const heats = [7, 7, 6, 5, 4, 3, 3, 2, 2, 1, 1, 2, 3, 5, 6, 7, 8, 8, 7, 6, 5, 4, 4, 3], codes = [2, 3, 61, 61, 63, 61, 3, 2, 0, 0, 1, 2]
        return {
            at: now, zone: -new Date().getTimezoneOffset() * 60,
            now: { heat: 7, feels: 4, code: 2, day: true, wind: 14, damp: 71 },
            hours: heats.map((h, i) => ({ at: now + i * hour, heat: h, rain: i > 1 && i < 6 ? 60 : 5, code: codes[i % codes.length], day: i < 3 || i > 14 })),
            days: [[2, 9, 3], [61, 7, 2], [71, 3, -2], [73, 1, -4], [2, 2, -5], [0, 4, -3], [1, 6, -1]].map((d, i) => ({ at: today.getTime() + i * 24 * hour, code: d[0], high: d[1], low: d[2], rain: 20 }))
        }
    }
    readonly property var said: preview ? example : Weather.answers[key] || null
    readonly property string name: preview ? "Rome" : place ? place.name || "Here" : ""
    /// The moment at the place, to be read with the UTC functions
    function there(at) { return new Date(at + said.zone * 1000) }
    function hourOf(at) { return String(there(at).getUTCHours()).padStart(2, "0") }
    function degrees(v) { return Math.round(unit === "f" ? v * 9 / 5 + 32 : v).toString().replace("-", "−") + "°" }
    readonly property var today: said ? said.days.find(d => there(d.at).getUTCDate() === there(clock.date.getTime()).getUTCDate()) || said.days[0] : null
    readonly property var coming: said ? said.days.filter(d => !today || d.at >= today.at) : []
    readonly property var hours: {
        if (!said) return []
        const from = clock.date.getTime(), next = said.hours.filter(h => h.at > from)
        return next.filter((h, i) => i % (wide ? 3 : 2) === 0).slice(0, large ? Math.floor((width - 40) / 48) : 4)
    }
    readonly property bool old: !!said && !preview && clock.date.getTime() - said.at > 3 * 3600000
    readonly property string words: said ? Weather.words(said.now.code) : ""
    readonly property string sign: said ? Weather.symbol(said.now.code, said.now.day) : ""
    /// How much of the light the clouds let through
    readonly property real clear: { const c = said ? said.now.code : 3; return c === 0 ? 0.8 : c === 1 ? 0.7 : c === 2 ? 0.55 : c === 3 ? 0.4 : 0.3 }
    padding: said ? 0 : Theme.space4
    readonly property string span_: today ? degrees(today.high) + " / " + degrees(today.low) : ""

    Nothing {
        visible: !widget.said
        iconName: "cloud-sun"
        title: widget.key === "" ? "Which place?" : Weather.failed[widget.key] ? "No answer" : "Asking"
        text: widget.key === "" ? (widget.small ? "" : "Only its rough position goes to Open-Meteo, nothing about you.") : Weather.failed[widget.key] ? (widget.small ? "It is asked again soon." : "Open-Meteo did not answer. It is asked again in a few minutes.") : ""
        action: widget.key === "" ? "Choose a place" : ""
        onTriggered: widget.setup()
    }

    // Its lines stand on those of the figure beside it where there is one
    component Hour: Item {
        id: hour
        required property var modelData
        readonly property bool beside: widget.wide
        height: beside ? 136 : 88
        Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: widget.hourOf(hour.modelData.at); textStyle: "caption"; color: Theme.textMuted }
        Glyph { anchors.horizontalCenter: parent.horizontalCenter; y: hour.beside ? 40 : 24; size: hour.beside ? 24 : 20; name: Weather.symbol(hour.modelData.code, hour.modelData.day); color: Theme.text }
        Label { y: hour.beside ? 102 : 52; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: widget.degrees(hour.modelData.heat); textStyle: "value" }
        Label { y: hour.beside ? 121 : 70; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: hour.modelData.rain >= 20 ? hour.modelData.rain + " %" : ""; textStyle: "micro"; color: Theme.textMuted }
    }
    component Days: Column {
        id: days
        property int count: 5
        property bool ranges: false
        readonly property var shown: widget.coming.slice(1, 1 + count)
        readonly property real low: Math.min(...shown.map(d => d.low))
        readonly property real high: Math.max(...shown.map(d => d.high), low + 1)
        spacing: Math.min(Theme.space3, (height - 24 * shown.length) / Math.max(1, shown.length - 1))
        Repeater {
            model: days.shown
            Item {
                id: day
                required property var modelData
                width: days.width
                height: 24
                Label { id: name; width: 36; anchors.verticalCenter: parent.verticalCenter; text: Words.DAYS[widget.there(day.modelData.at).getUTCDay()].slice(0, 3); color: Theme.text }
                Glyph { x: days.ranges ? 48 : 36; anchors.verticalCenter: parent.verticalCenter; size: 18; name: Weather.symbol(day.modelData.code, true); color: Theme.text }
                Label { visible: days.ranges; x: 80; width: 32; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; text: widget.degrees(day.modelData.low); textStyle: "value"; color: Theme.textMuted }
                Range {
                    visible: days.ranges
                    anchors.verticalCenter: parent.verticalCenter
                    x: 124
                    width: parent.width - x - 44
                    from: (day.modelData.low - days.low) / (days.high - days.low)
                    to: (day.modelData.high - days.low) / (days.high - days.low)
                }
                Label { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: days.ranges ? widget.degrees(day.modelData.high) : widget.degrees(day.modelData.high) + " / " + widget.degrees(day.modelData.low); textStyle: "value"; color: days.ranges ? Theme.text : Theme.textMuted }
            }
        }
    }

    HoverHandler { id: over; enabled: !widget.preview }
    GlassCard {
        id: glass
        visible: !!widget.said
        readonly property real air: widget.small ? 0 : Theme.space2
        x: air
        y: air
        width: widget.wide ? parent.width / 2 - air : parent.width - 2 * air
        height: widget.tall ? 168 : widget.large ? 116 : parent.height - 2 * air
        // Its corners run along with those of the plate
        radius: widget.radius - air
        pane: 0.68
        running: over.hovered && widget.live
        ink: Theme.mix(Theme.surface, Theme.light, widget.clear)
        // By day the red of the sun, by night the pale back of the moon
        second: Theme.mix(Theme.surface, widget.said && !widget.said.now.day ? Theme.textMuted : LightFall.ember, widget.clear)
        Reading { y: widget.large ? -Theme.space2 : 0; width: parent.width; caption: widget.name; value: widget.said ? widget.degrees(widget.said.now.heat) : "" }
        Column {
            // Large: beside the figure
            x: widget.large ? 96 : 0
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -Theme.space2
            width: parent.width - x
            Label { width: parent.width; elide: Text.ElideRight; text: widget.words; textStyle: "body" }
            Label { width: parent.width; elide: Text.ElideRight; text: widget.old ? "Asked " + Words.ago(new Date(widget.said.at), clock.date) : widget.span_; textStyle: "caption"; color: Theme.mix(Theme.textMuted, Theme.text, 0.6) }
        }
        beside: Item {
            anchors { fill: parent; margins: Theme.space1 }
            Glyph { anchors.right: parent.right; size: 28; name: widget.sign; color: Theme.text }
            Label { visible: widget.large; anchors { right: parent.right; bottom: parent.bottom } text: widget.said ? "Feels like " + widget.degrees(widget.said.now.feels) : ""; textStyle: "caption"; color: Theme.textMuted }
        }
    }
    // The hours: beside it, or large under it
    Row {
        id: strip
        visible: (widget.wide || widget.large) && !!widget.said
        x: widget.wide ? parent.width / 2 + Theme.space3 : Theme.space4
        y: widget.wide ? Theme.space4 : glass.y + glass.height + Theme.space3
        width: parent.width - x - (widget.wide ? Theme.space3 : Theme.space4)
        Repeater { model: strip.visible ? widget.hours : []; Hour { width: strip.width / widget.hours.length } }
    }
    Days {
        visible: (widget.tall || widget.large) && !!widget.said
        ranges: widget.large
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space4 }
        height: parent.height - Theme.space4 - glass.y - glass.height - (widget.large ? 88 + Theme.space1 : 0) - Theme.space3
        count: Math.max(2, widget.large ? Math.min(6, Math.floor((height + 2) / 26)) : Math.floor((height + 8) / 32))
    }
}
