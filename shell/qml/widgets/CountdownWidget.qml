// The days until a date one looks forward to, or since one. Without one of his own it counts to the
// New Year.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import "read/words.js" as Words

DeskWidget {
    id: widget

    property string title: ""
    /// "2026-12-24", or "" for the New Year
    property string date: ""

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Hours }
    readonly property var now: clock.date
    readonly property var day: {
        const m = /^(\d{4})-(\d\d?)-(\d\d?)$/.exec(date)
        return m ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3])) : new Date(now.getFullYear() + 1, 0, 1)
    }
    readonly property int gap: Words.daysTo(now, day)
    readonly property int away: Math.abs(gap)
    readonly property string name: title !== "" ? title : date === "" ? "New Year" : gap >= 0 ? "Until" : "Since"
    readonly property string unit: gap === 0 ? "" : (away === 1 ? "day" : "days") + (gap < 0 ? " ago" : "")
    readonly property string when: Words.DAYS[day.getDay()] + ", " + day.getDate() + " " + Words.MONTHS[day.getMonth()] + " " + day.getFullYear()
    readonly property string brief: day.getDate() + " " + Words.MONTHS[day.getMonth()]
    /// The same in weeks or in months and days
    readonly property string other: {
        if (away < 14) return gap === 0 ? "" : Math.floor(away / 7) === 1 ? (away === 7 ? "One week" : "One week and " + (away - 7) + (away === 8 ? " day" : " days")) : ""
        if (away < 70) return Math.floor(away / 7) + " weeks" + (away % 7 ? " and " + away % 7 + (away % 7 === 1 ? " day" : " days") : "")
        if (away > 700) return "About " + (Math.round(away / 36.525) / 10).toFixed(1).replace(".0", "") + " years"
        return "About " + Math.round(away / 30.44) + " months"
    }

    readonly property bool high: tall || large
    readonly property real half: wide ? (width - 2 * padding - Theme.space5) / 2 : width - 2 * padding

    // Small and wide: a figure among the others, on their line
    Reading {
        visible: !widget.high
        width: widget.half
        caption: widget.name
        value: widget.gap === 0 ? "Today" : String(widget.away)
        unit: widget.unit
        textStyle: widget.gap === 0 ? "title-lg" : "emblem"
    }
    Label { visible: !widget.high; anchors.bottom: parent.bottom; width: widget.half; elide: Text.ElideRight; text: widget.wide ? widget.brief + " " + widget.day.getFullYear() : widget.brief; textStyle: "caption"; color: Theme.textMuted }

    // Tall and large: the figure alone, as a leaf of a calendar
    Label { visible: widget.high; width: parent.width; elide: Text.ElideRight; text: widget.name; textStyle: widget.large ? "title" : "caption"; font.italic: widget.large; color: widget.large ? Theme.text : Theme.textMuted }
    Figure {
        id: big
        visible: widget.high
        y: Math.round((widget.tall ? 60 : 88) - middle)
        width: parent.width
        textStyle: "clock"
        pixelSize: widget.gap === 0 ? (widget.large ? 120 : 52) : widget.large ? 132 : String(widget.away).length > 3 ? 52 : String(widget.away).length > 2 ? 64 : leafSize
        value: widget.gap === 0 ? "Today" : String(widget.away)
        unit: widget.unit
    }

    // A stroke for every day, for every week when they are too many, for every month when those are:
    // a week, a quarter or a year to a line where there is room, one line or two in small and wide
    readonly property string each: away <= 28 ? "day" : away <= 364 ? "week" : "month"
    readonly property int strokes: each === "day" ? away : each === "week" ? Math.round(away / 7) : Math.min(120, Math.round(away / 30.44))
    readonly property int line: high ? (each === "day" ? 7 : each === "week" ? 13 : 12) : strokes > 28 ? Math.ceil(strokes / 2) : Math.max(1, strokes)
    Item {
        id: tally
        visible: widget.gap !== 0
        readonly property int lines: Math.ceil(widget.strokes / widget.line)
        readonly property real gap: widget.high ? 6 : Theme.space1
        /// A stroke stands no further from the next than this, so few of them stay together
        readonly property real pitch: Math.min(widget.high ? width : 18, (width - 2) / Math.max(1, widget.line - 1))
        readonly property real room: widget.high ? parent.height - (widget.tall ? 112 : 156) - foot.height - Theme.space4 : widget.wide ? 56 : 24
        readonly property real tallness: Math.max(4, Math.min(widget.high ? 48 : 56, (room + gap) / lines - gap))
        anchors { right: parent.right; bottom: widget.high ? foot.top : parent.bottom; bottomMargin: widget.high ? Theme.space4 : 16 + Theme.space2 }
        width: widget.half
        height: lines * (tallness + gap) - gap
        Repeater {
            model: tally.visible ? widget.strokes : 0
            Rectangle {
                required property int index
                x: Math.round((index % widget.line) * tally.pitch)
                y: Math.floor(index / widget.line) * (tally.tallness + tally.gap)
                width: 2
                height: tally.tallness
                radius: 1
                color: Theme.text
            }
        }
    }
    Label { visible: widget.wide; anchors.right: parent.right; width: widget.half; elide: Text.ElideRight; text: widget.other; textStyle: "caption"; color: Theme.textMuted }
    Label { visible: widget.wide && widget.gap !== 0; anchors { right: parent.right; bottom: parent.bottom } width: widget.half; elide: Text.ElideRight; text: "Each stroke a " + widget.each; textStyle: "caption"; color: Theme.textMuted }
    Column {
        id: foot
        visible: widget.high
        anchors.bottom: parent.bottom
        width: parent.width
        Label { visible: widget.other !== ""; width: parent.width; wrapMode: widget.tall ? Text.Wrap : Text.NoWrap; elide: widget.tall ? Text.ElideNone : Text.ElideRight; text: widget.other; textStyle: "body" }
        Label { width: parent.width; elide: Text.ElideRight; text: widget.large ? widget.when : widget.brief; textStyle: "caption"; color: Theme.textMuted }
    }
}
