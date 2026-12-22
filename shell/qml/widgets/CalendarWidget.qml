// Today as a leaf of a calendar and the month it stands in. Days with an event in the calendar of
// the Strix app carry a mark, where one is signed in to it; without it the month is just a month.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    property bool weeks: false

    opens: "Open the calendar"
    onOpened: Quickshell.execDetached(["uwsm", "app", "--", "strix-planner"])

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Hours }
    Use { of: Agenda; when: widget.live && !widget.preview }
    readonly property var now: clock.date
    /// Months turned away from this one
    property int turned: 0
    readonly property date month: new Date(now.getFullYear(), now.getMonth() + turned, 1)
    onTurnedChanged: if (!preview) Agenda.reach(turned)
    // It comes back to today with the new day
    readonly property int day: now.getDate()
    onDayChanged: turned = 0

    readonly property var marks: {
        const out = {}
        for (const e of Agenda.events) {
            const to = e.all ? new Date(e.end.getTime() - 1) : e.end
            for (let d = Words.startOf(e.start), i = 0; d <= to && i < 62; d = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1), i++) {
                const k = d.getFullYear() + "-" + d.getMonth() + "-" + d.getDate()
                out[k] = (out[k] || 0) + 1
            }
        }
        return out
    }
    readonly property int today: Agenda.of(now).length
    readonly property string note: Agenda.state === "ready" ? (today === 0 ? "No events" : today === 1 ? "1 event" : today + " events") : Words.MONTHS[now.getMonth()]

    // The leaf: the day of the week, its number, large, and what is on
    Item {
        id: leaf
        visible: !widget.large
        width: widget.wide ? Math.max(104, parent.width - month.width - Theme.space5) : parent.width
        height: widget.tall ? 124 : parent.height
        Label { width: parent.width; elide: Text.ElideRight; text: Words.DAYS[widget.now.getDay()]; textStyle: "caption"; color: Theme.textMuted }
        Figure { y: widget.tall ? 14 : Math.round(parent.height / 2 - middle); textStyle: "clock"; pixelSize: leafSize; value: String(widget.now.getDate()) }
        Label {
            visible: !widget.tall
            anchors.bottom: parent.bottom
            width: parent.width
            elide: Text.ElideRight
            text: widget.small && Agenda.state === "ready" ? widget.note : Words.MONTHS[widget.now.getMonth()] + (widget.wide && Agenda.state === "ready" ? ", " + widget.note.toLowerCase() : "")
            textStyle: "caption"
            color: Theme.textMuted
        }
    }

    // The head of the large one: the month, and the arrows that turn it
    Item {
        id: head
        visible: widget.large
        width: parent.width
        height: Theme.control
        Label { anchors.verticalCenter: parent.verticalCenter; text: Words.MONTHS[widget.month.getMonth()] + (widget.month.getFullYear() !== widget.now.getFullYear() || widget.cols > 3 ? " " + widget.month.getFullYear() : ""); textStyle: "title"; font.italic: true }
        Row {
            anchors { right: parent.right; rightMargin: -Theme.space2; verticalCenter: parent.verticalCenter }
            IconButton { visible: widget.turned !== 0; iconName: "undo-2"; Accessible.name: "Back to today"; onClicked: widget.turned = 0 }
            IconButton { iconName: "chevron-left"; Accessible.name: "Month before"; onClicked: widget.turned -= 1 }
            IconButton { iconName: "chevron-right"; Accessible.name: "Month after"; onClicked: widget.turned += 1 }
        }
    }
    Month {
        id: month
        visible: !widget.small
        anchors { right: parent.right; bottom: parent.bottom }
        width: widget.wide ? Math.min(176, parent.width * 0.58) : parent.width
        height: widget.wide ? parent.height : widget.tall ? parent.height - leaf.height - Theme.space3 : parent.height - head.height - Theme.space3
        month: widget.month
        today: widget.now
        weeks: widget.weeks && widget.large
        marks: widget.marks
    }
}
