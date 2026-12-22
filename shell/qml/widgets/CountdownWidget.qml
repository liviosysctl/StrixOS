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
        return "About " + Math.round(away / 30.44) + " months"
    }

    Label { width: parent.width; elide: Text.ElideRight; text: widget.name; textStyle: widget.large ? "title" : "caption"; font.italic: widget.large; color: widget.large ? Theme.text : Theme.textMuted }
    Figure {
        id: big
        visible: widget.gap !== 0
        y: Math.round((widget.tall ? 64 : widget.large ? 120 : parent.height / 2) - middle)
        width: widget.wide ? parent.width / 2 : parent.width
        textStyle: "clock"
        pixelSize: widget.large ? 156 : String(widget.away).length > 2 && widget.cols < 4 ? 64 : 92
        value: String(widget.away)
        unit: widget.unit
    }
    Label { visible: widget.gap === 0; y: (widget.tall ? 64 : widget.large ? 120 : parent.height / 2) - height / 2; text: "Today"; textStyle: widget.large ? "display" : "emblem" }

    // A stroke for every day that is left, for every week when they are too many
    readonly property int strokes: away <= 60 ? away : Math.round(away / 7)
    Item {
        id: tally
        visible: !widget.small && widget.gap > 0
        readonly property int line: Math.max(1, Math.floor((width + 4) / 6))
        readonly property int lines: Math.ceil(Math.min(widget.strokes, 200) / line)
        readonly property real tallness: widget.wide ? 24 : widget.large && lines === 1 ? 48 : widget.large && lines < 4 ? 24 : 16
        anchors { right: parent.right; bottom: foot.top; bottomMargin: widget.wide ? Theme.space2 : Theme.space4 }
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: lines * (tallness + Theme.space1) - Theme.space1
        Repeater {
            model: tally.visible ? Math.min(widget.strokes, 200) : 0
            Rectangle {
                required property int index
                x: (index % tally.line) * 6
                y: Math.floor(index / tally.line) * (tally.tallness + Theme.space1)
                width: 2
                height: tally.tallness
                radius: 1
                color: Theme.text
            }
        }
    }
    Column {
        id: foot
        anchors { right: parent.right; bottom: parent.bottom }
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        Label { visible: !widget.small && !widget.wide && widget.other !== ""; width: parent.width; wrapMode: widget.tall ? Text.Wrap : Text.NoWrap; elide: widget.tall ? Text.ElideNone : Text.ElideRight; text: widget.other; textStyle: "body" }
        Label { width: parent.width; elide: Text.ElideRight; text: widget.large ? widget.when : widget.wide ? (widget.strokes === widget.away ? "Each stroke a day" : "Each stroke a week") : widget.brief; textStyle: "caption"; color: Theme.textMuted }
    }
    Label { visible: widget.wide; anchors.bottom: parent.bottom; width: (parent.width - Theme.space5) / 2; elide: Text.ElideRight; text: widget.brief + " " + widget.day.getFullYear(); textStyle: "caption"; color: Theme.textMuted }
}
