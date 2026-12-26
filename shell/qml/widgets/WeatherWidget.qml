// The weather at a place: now, the next hours and the week. The place is set in the options; until
// then nothing is asked anywhere (read/Weather.qml says what is asked, and of whom).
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
        return next.filter((h, i) => i % (wide ? 3 : 2) === 0).slice(0, large ? Math.floor((width - 32) / 48) : 4)
    }
    readonly property bool old: !!said && !preview && clock.date.getTime() - said.at > 3 * 3600000
    readonly property string words: said ? Weather.words(said.now.code) : ""
    readonly property string sign: said ? Weather.symbol(said.now.code, said.now.day) : ""
    readonly property string span_: today ? degrees(today.high) + " / " + degrees(today.low) : ""

    Nothing {
        visible: !widget.said
        iconName: "cloud-sun"
        title: widget.key === "" ? "Which place?" : Weather.failed[widget.key] ? "No answer" : "Asking"
        text: widget.key === "" ? (widget.small ? "" : "Only its rough position goes to Open-Meteo, nothing about you.") : Weather.failed[widget.key] ? (widget.small ? "It is asked again soon." : "Open-Meteo did not answer. It is asked again in a few minutes.") : ""
        action: widget.key === "" ? "Choose a place" : ""
        onTriggered: widget.setup()
    }

    component Now: Item {
        Reading { width: parent.width; caption: widget.name; value: widget.said ? widget.degrees(widget.said.now.heat) : ""; textStyle: "emblem" }
        Glyph { id: big; anchors { right: parent.right; rightMargin: widget.wide ? Theme.space4 : 0 } y: 41; size: 36; name: widget.sign; color: Theme.text }
    }
    component Words_: Column {
        Label { width: parent.width; elide: Text.ElideRight; text: widget.words; textStyle: "body" }
        Label { width: parent.width; elide: Text.ElideRight; text: widget.old ? "Asked " + Words.ago(new Date(widget.said.at), clock.date) : widget.span_ + (widget.large ? ", feels like " + widget.degrees(widget.said ? widget.said.now.feels : 0) : ""); textStyle: "caption"; color: Theme.textMuted }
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

    Item {
        anchors.fill: parent
        visible: !!widget.said
        Now { id: now; width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width; height: 86 }
        Words_ {
            id: words
            // Large: beside the figure, so the week has room under the hours
            x: widget.large ? 104 : 0
            y: widget.wide || widget.small ? parent.height - height : widget.large ? 46 : 96
            width: now.width - (widget.large ? x + 48 : 0)
        }
        Row {
            visible: widget.wide
            anchors.right: parent.right
            width: (parent.width - Theme.space5) / 2
            Repeater { model: widget.wide ? widget.hours : []; Hour { width: (widget.width - 32 - Theme.space5) / 2 / widget.hours.length } }
        }
        Row {
            id: strip
            visible: widget.large
            y: 100
            width: parent.width
            Repeater { model: widget.large ? widget.hours : []; Hour { width: strip.width / widget.hours.length } }
        }
        Days { visible: widget.tall; anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 96 - 38 - Theme.space5; count: Math.max(2, Math.floor((height + 8) / 32)) }
        Days { visible: widget.large; ranges: true; anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 100 - 88 - Theme.space2; count: Math.min(6, Math.max(2, Math.floor((height + 2) / 26))) }
    }
}
