// The open to-dos of the Strix app, to be ticked off here; large takes a new one too.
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

    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Hours }
    Use { of: Todos; when: widget.live && !widget.preview }
    readonly property var example: {
        const at = days => { const d = new Date(clock.date); d.setDate(d.getDate() + days); return d }
        return [["Renew the passport", 0], ["Water the plants", 0], ["Send the invoice", 1], ["Book the train to Bern", 3], ["Clean the keyboard", null], ["Back up the photos", null], ["Return the books", null], ["Sharpen the knives", null]]
            .map((t, i) => ({ key: "e" + i, title: t[0], due: t[1] === null ? null : at(t[1]), late: false, list: "" }))
    }
    // In the shelf nobody is asked: what is known already, or an example
    readonly property bool sample: preview && (Todos.state !== "ready" || Todos.open.length === 0)
    readonly property var list: sample ? example : Todos.open
    readonly property int left_: sample ? example.length : Todos.left
    readonly property var next: list.find(t => !Todos.ticked[t.key]) || null
    readonly property int late: list.filter(t => t.late && !Todos.ticked[t.key] && Words.daysTo(clock.date, t.due) < 0).length
    function due(t) {
        if (!t.due) return ""
        const n = Words.daysTo(clock.date, t.due)
        return n < 0 ? "Late" : n === 0 ? "Today" : n === 1 ? "Tomorrow" : n < 7 ? Words.DAYS[t.due.getDay()].slice(0, 3) : t.due.getDate() + " " + Words.MONTHS[t.due.getMonth()].slice(0, 3)
    }

    Account {
        visible: !widget.sample && (from === "signedout" || from === "absent" || from === "ready" && bare && !widget.large)
        from: Todos.state
        bare: widget.list.length === 0
        what: "Your list"
        sign: from === "ready" ? "circle-check" : "list-todo"
        rest: "All done"
        more: "Nothing is open."
        brief: widget.small
    }

    component Tick: Item {
        id: tick
        property var it: null
        /// The day beside it
        property bool days: true
        readonly property bool gone: Todos.ticked[it.key] === true
        /// The title takes two lines
        property bool two: false
        height: two ? 44 : 28
        Accessible.role: Accessible.CheckBox
        Accessible.name: it.title
        Accessible.checked: gone
        Accessible.onPressAction: Todos.tick(it.key)
        Rectangle {
            anchors { fill: parent; leftMargin: -Theme.space2; rightMargin: -Theme.space2 }
            radius: Theme.radiusSm
            color: Theme.alpha(Theme.text, tap.pressed ? 0.12 : over.hovered ? 0.07 : 0)
            Behavior on color { ColorAnimation { duration: Theme.durFast } }
        }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Todos.tick(tick.it.key) }
        Rectangle {
            id: box
            y: 6
            width: 16
            height: 16
            radius: 4
            color: tick.gone ? Theme.text : "transparent"
            border.width: 1
            border.color: tick.gone ? Theme.text : Theme.alpha(Theme.text, over.hovered ? 0.8 : 0.5)
            Behavior on color { ColorAnimation { duration: Theme.durFast } }
            Icon { anchors.centerIn: parent; name: "check"; size: 12; color: Theme.background; opacity: tick.gone ? 1 : 0; scale: tick.gone ? 1 : 0.6; Behavior on scale { NumberAnimation { duration: Theme.durFast } } }
        }
        Label {
            id: words
            x: 16 + Theme.space2
            width: parent.width - x - (when.text !== "" ? when.width + Theme.space2 : 0)
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: tick.two ? Text.Wrap : Text.NoWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: tick.it.title
            color: tick.gone ? Theme.textMuted : Theme.text
            font.strikeout: tick.gone
        }
        Label {
            id: when
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: tick.days ? widget.due(tick.it) : ""
            textStyle: "caption"
            color: text === "Late" ? Theme.text : Theme.textMuted
            font.weight: text === "Late" ? Font.DemiBold : Font.Normal
        }
    }
    component Ticks: Column {
        id: ticks
        property bool days: true
        // Where it is narrow a long title takes two lines; what does not fit whole stays away
        readonly property var shown: {
            const out = []
            let room = height
            for (const t of widget.list) {
                const two = !days && measure.advanceWidth(t.title) > width - 16 - Theme.space2
                room -= two ? 44 : 28
                if (room < 0) break
                out.push({ it: t, two: two })
            }
            return out
        }
        FontMetrics { id: measure; font.family: Theme.styles.body.family; font.pixelSize: Theme.styles.body.pixelSize; font.weight: Theme.styles.body.weight }
        Repeater { model: ticks.shown; Tick { id: one; required property var modelData; it: one.modelData.it; two: modelData.two; width: ticks.width; days: ticks.days } }
    }

    Item {
        anchors.fill: parent
        visible: widget.list.length > 0 || widget.large && Todos.state === "ready"
        Reading { id: head; width: widget.wide ? (parent.width - Theme.space5) * 0.3 : parent.width; caption: Todos.trouble || "To do"; value: String(widget.left_); unit: widget.left_ === 1 ? "is open" : "open" }
        // Small and wide say what is first or late at the foot
        Label {
            visible: widget.small
            anchors.bottom: parent.bottom
            width: parent.width
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            text: widget.next ? widget.next.title : "All done"
            textStyle: "heading"
        }
        Label { visible: widget.wide; anchors.bottom: parent.bottom; width: head.width; elide: Text.ElideRight; text: widget.late > 0 ? widget.late + " late" : ""; textStyle: "caption"; color: Theme.textMuted }
        Ticks { visible: widget.wide; anchors { right: parent.right } y: -4; width: (parent.width - Theme.space5) * 0.7; height: parent.height + 8; days: width > 200 }
        Ticks { visible: widget.tall; y: 72; width: parent.width; height: parent.height - y; days: false }
        Ticks { visible: widget.large; y: 72; width: parent.width; height: parent.height - y - 40 }
        Label { visible: widget.large && widget.list.length === 0; y: 76; text: "All done. Nothing is open."; textStyle: "caption"; color: Theme.textMuted }
        TextField {
            id: more
            visible: widget.large
            anchors.bottom: parent.bottom
            width: parent.width
            placeholderText: "Add a to-do"
            iconName: "plus"
            field.onActiveFocusChanged: widget.typing = more.field.activeFocus
            // What was typed stays until the app has it
            onAccepted: { const said = text; Todos.add(said, ok => { if (ok && more.text === said) more.text = "" }) }
            Component.onCompleted: field.Accessible.name = placeholderText
            Connections { target: widget; function onTypingChanged() { if (!widget.typing) more.field.focus = false } }
        }
    }
}
