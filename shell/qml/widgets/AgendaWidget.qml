// What comes next in the calendar of the Strix app.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    opens: "Open the planner"
    onOpened: Quickshell.execDetached(["uwsm", "app", "--", "strix-planner"])

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }
    Use { of: Agenda; when: widget.live && !widget.preview }
    readonly property var example: {
        const at = (days, h, m) => { const d = new Date(clock.date); d.setDate(d.getDate() + days); d.setHours(h, m, 0, 0); return d }
        const event = (title, days, h, m) => ({ key: title, title: title, start: at(days, h, m), end: at(days, h + 1, m), all: false })
        return [event("Dentist", 1, 9, 30), event("Dinner with Nora", 1, 19, 0), event("Band practice", 2, 18, 30), event("Train to Bern", 4, 8, 2), event("Call with the landlord", 5, 14, 0), event("Concert", 6, 20, 0)]
    }
    // In the shelf nobody is asked: what is known already, or an example
    readonly property bool sample: preview && (Agenda.state !== "ready" || Agenda.events.length === 0)
    readonly property var list: sample ? example : Agenda.state === "ready" ? Agenda.after(clock.date, 24) : []
    /// The next that has a time; one that lasts the whole day stands in the list only
    readonly property var first: list.find(e => !e.all) || list[0] || null
    readonly property var others: list.filter(e => e !== first)
    readonly property bool now: !!first && !first.all && first.start <= clock.date
    readonly property bool soon: !!first && !first.all && !now && first.start - clock.date < 3600000

    Account {
        visible: !widget.sample && (from === "signedout" || from === "absent" || from === "ready" && bare)
        from: Agenda.state
        bare: widget.list.length === 0
        what: "Your calendar"
        sign: "calendar-clock"
        rest: "Nothing ahead"
        more: "The next weeks are free."
        brief: widget.small
    }

    /// The height of the next one, over the list of the others
    readonly property int head: tall ? 112 : 128

    component Next: Item {
        id: next
        Reading {
            width: parent.width
            caption: !widget.first ? "" : widget.now ? "Now, until " + Words.clock(widget.first.end) : widget.soon ? "Starts in" : Words.day(widget.first.start, clock.date)
            value: !widget.first ? "" : widget.soon ? String(Math.max(1, Math.round((widget.first.start - clock.date) / 60000))) : widget.first.all ? "All day" : Words.clock(widget.first.start)
            unit: widget.soon ? "min" : ""
        }
        Label {
            anchors.bottom: parent.bottom
            width: parent.width
            wrapMode: Text.Wrap
            maximumLineCount: widget.tall ? 2 : 3
            elide: Text.ElideRight
            text: widget.first ? widget.first.title : ""
            textStyle: "heading"
        }
    }
    // The rest by days: the day once, its events under it
    component Rest: Column {
        id: rest
        /// Heads for the days
        property bool days: true
        /// The time under the title, where both do not fit beside one another
        readonly property bool two: width < 200
        readonly property var lines: {
            const out = []
            let day = widget.first ? Words.startOf(widget.first.start).getTime() : 0, room = height + spacing
            for (const e of widget.others) {
                const d = Math.max(Words.startOf(e.start).getTime(), Words.startOf(clock.date).getTime())
                const head = days && (d !== day || out.length === 0)
                const needs = (head ? (out.length ? 32 : 24) : 0) + (two ? 40 : 24) + spacing
                if (needs > room) break
                if (head) out.push({ head: Words.day(new Date(d), clock.date), gap: out.length > 0 })
                room -= needs
                day = d
                out.push({ event: e })
            }
            return out
        }
        Repeater {
            model: rest.lines
            Item {
                id: line
                required property var modelData
                readonly property var event: modelData.event || null
                width: rest.width
                height: event ? (rest.two ? 40 : 24) : modelData.gap ? 32 : 24
                readonly property string time: !event ? "" : event.all ? "All day" : (rest.days ? "" : Words.daysTo(clock.date, event.start) > 0 ? Words.DAYS[event.start.getDay()].slice(0, 3) + " " : "") + Words.clock(event.start)
                Label { visible: !line.event; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.space1; text: line.modelData.head || ""; textStyle: "caption"; color: Theme.textMuted }
                Entry { visible: !!line.event; width: parent.width; height: 24; text: line.event ? line.event.title : ""; value: rest.two ? "" : line.time }
                Label { visible: !!line.event && rest.two; y: 20; text: line.time; textStyle: "caption"; color: Theme.textMuted }
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: !!widget.first
        Next { width: widget.wide ? (parent.width - Theme.space5) * 0.38 : parent.width; height: widget.small || widget.wide ? parent.height : Math.min(widget.head, parent.height) }
        Rest { visible: widget.wide; days: false; anchors.right: parent.right; width: (parent.width - Theme.space5) * 0.62; y: -4; height: parent.height + 8; spacing: Theme.space1 }
        Rectangle { visible: widget.tall || widget.large; y: widget.head + Theme.space3; width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.14) }
        Rest { visible: widget.tall || widget.large; y: widget.head + Theme.space4; width: parent.width; height: parent.height - y + 4 }
        Label { visible: widget.wide && widget.others.length === 0; anchors.right: parent.right; text: "Nothing after it"; textStyle: "caption"; color: Theme.textMuted }
    }
}
