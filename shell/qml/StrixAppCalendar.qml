// The calendar in the Strix app: a week by its hours, a month, or what comes as a list. One line
// adds an appointment on the day that is picked: "14:00-15:30 Physics", "fri 9:00 Dentist",
// "Holiday" for the whole day. To-dos stand on the day they are due.
import QtQuick
import Strix

Item {
    id: root

    property var app
    property bool shown: false
    /// What Page Up and Page Down turn
    readonly property Item scroller: view === 0 ? hours : null
    readonly property var store: app ? app.store : null
    property int view: 0
    property date day: new Date()
    readonly property date today: new Date()

    readonly property date monday: { const d = new Date(day); return new Date(d.getFullYear(), d.getMonth(), d.getDate() - (d.getDay() + 6) % 7) }
    /// The first day the month shows: the Monday of its first week
    readonly property date first: { const d = new Date(day.getFullYear(), day.getMonth(), 1); return new Date(d.getFullYear(), d.getMonth(), 1 - (d.getDay() + 6) % 7) }
    function plus(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
    onDayChanged: reach()
    onViewChanged: reach()
    /// It is seen and knows where to ask
    readonly property bool live: shown && store !== null
    onLiveChanged: reach()
    function reach() { if (store) store.reach(root.view === 1 ? root.first : root.monday, root.plus(root.view === 1 ? root.first : root.monday, 42)) }
    function step(by) { root.day = root.view === 1 ? new Date(root.day.getFullYear(), root.day.getMonth() + by, 1) : root.plus(root.day, 7 * by) }

    function on(d, whole) {
        if (!store) return []
        const next = root.plus(d, 1)
        return store.events.filter(e => {
            const s = new Date(e.starts_at || e.due), t = new Date(e.ends_at || e.starts_at || e.due)
            const flat = e.all_day || e.kind !== "event"
            return flat === whole && s < next && (flat && e.ends_at ? t > d : s >= d)
        }).sort((a, b) => new Date(a.starts_at || a.due) - new Date(b.starts_at || b.due))
    }
    function tone(e) { return e.kind !== "event" ? Theme.textMuted : (e.tags || []).indexOf("Rechnung") >= 0 ? Theme.chart3 : Theme.chart2 }

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        reading: Qt.formatDate(root.view === 1 ? root.day : root.monday, width < 760 ? "MMM yyyy" : "MMMM yyyy")
        caption: root.view === 1 ? "" : Qt.formatDate(root.monday, "d MMM") + " to " + Qt.formatDate(root.plus(root.monday, 6), "d MMM")
        aside: Row {
            spacing: Theme.space2
            IconButton { iconName: "chevron-left"; Accessible.name: "Earlier"; onClicked: root.step(-1) }
            Button { text: "Today"; onClicked: root.day = new Date() }
            IconButton { iconName: "chevron-right"; Accessible.name: "Later"; onClicked: root.step(1) }
            Segmented { model: ["Week", "Month", "List"]; Binding on currentIndex { value: root.view; restoreMode: Binding.RestoreNone } onActivated: index => root.view = index }
        }
    }
    StrixAppAdd {
        id: field
        store: root.store
        anchors { left: parent.left; top: head.bottom; topMargin: Theme.space5 }
        width: Math.min(parent.width, widest)
        placeholderText: Qt.formatDate(root.day, "ddd d MMM") + ": 14:00-15:30 Physics"
        make: text => root.store.parseEvent(text, root.day)
    }

    // ------------------------------------------------------------------ The week
    Item {
        id: week
        visible: root.view === 0
        anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; topMargin: Theme.space3 }
        clip: true
        readonly property real gutter: 48
        readonly property real dayWide: (width - gutter) / 7
        readonly property real hour: 46
        /// As many rows as the fullest day has things without an hour
        readonly property int flat: { let n = 0; for (let i = 0; i < 7; i++) n = Math.max(n, root.on(root.plus(root.monday, i), true).length); return Math.min(4, n) }

        Item {
            id: names
            width: parent.width
            height: 46 + week.flat * 22 + (week.flat > 0 ? Theme.space2 : 0)
            // One stop for the keyboard: Left and Right go through the days, the line above adds to
            // the one that is picked
            activeFocusOnTab: true
            Keys.onLeftPressed: root.day = root.plus(root.day, -1)
            Keys.onRightPressed: root.day = root.plus(root.day, 1)
            Accessible.name: Qt.formatDate(root.day, "dddd, d MMMM")
            Repeater {
                model: 7
                Item {
                    id: heading
                    required property int index
                    readonly property date date: root.plus(root.monday, index)
                    readonly property bool now: root.store && root.store.same(date, root.today)
                    readonly property bool picked: root.store && root.store.same(date, root.day)
                    x: week.gutter + index * week.dayWide
                    width: week.dayWide
                    height: names.height
                    Rectangle {
                        anchors { fill: parent; margins: 2 }
                        radius: Theme.radiusMd
                        color: heading.picked ? Theme.alpha(Theme.surfaceRaised, 0.8) : "transparent"
                        border { width: Theme.lineBold; color: heading.picked && names.activeFocus ? Theme.focus : "transparent" }
                    }
                    TapHandler { onTapped: root.day = heading.date }
                    Accessible.role: Accessible.Button
                    Accessible.name: Qt.formatDate(heading.date, "dddd, d MMMM")
                    Accessible.onPressAction: root.day = heading.date
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    Row {
                        y: Theme.space3
                        x: Theme.space2
                        spacing: Theme.space2
                        Label { id: n; textStyle: "subtitle"; color: heading.now ? Theme.accentText : Theme.text; text: heading.date.getDate() }
                        Label { anchors.baseline: n.baseline; textStyle: "caption"; color: heading.now ? Theme.accentText : Theme.textMuted; text: Qt.formatDate(heading.date, "ddd") }
                    }
                    Column {
                        y: 46
                        width: parent.width
                        spacing: 2
                        Repeater { model: root.on(heading.date, true).slice(0, 4); Mark { required property var modelData; event: modelData; x: 3; width: heading.width - 6; height: 20 } }
                    }
                }
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.border }
        }
        Flickable {
            id: hours
            anchors { left: parent.left; right: parent.right; top: names.bottom; bottom: parent.bottom }
            contentHeight: 24 * week.hour
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // It opens where a day begins
            Component.onCompleted: contentY = 7 * week.hour
            Repeater {
                model: 24
                Item {
                    required property int index
                    y: index * week.hour
                    width: hours.width
                    height: week.hour
                    Rectangle { x: week.gutter; width: parent.width - x; height: Theme.lineHair; color: Theme.border; opacity: 0.6 }
                    Label { visible: parent.index > 0; x: Theme.space3; y: -8; textStyle: "micro"; color: Theme.textFaint; text: (parent.index < 10 ? "0" : "") + parent.index + ":00" }
                }
            }
            Repeater {
                model: 7
                Item {
                    id: column
                    required property int index
                    readonly property date date: root.plus(root.monday, index)
                    readonly property var laid: root.lay(root.on(date, false), date)
                    x: week.gutter + index * week.dayWide
                    width: week.dayWide
                    height: hours.contentHeight
                    Rectangle { width: Theme.lineHair; height: parent.height; color: Theme.border; opacity: 0.6 }
                    // A press on a free hour writes it into the field
                    // look: pointer because the field takes the hour from the keyboard as well
                    TapHandler { onTapped: point => { root.day = column.date; const h = Math.floor(point.position.y / week.hour * 2) / 2; field.text = Math.floor(h) + ":" + (h % 1 ? "30" : "00") + " "; field.field.forceActiveFocus() } }
                    Repeater {
                        model: column.laid
                        Mark {
                            required property var modelData
                            event: modelData.event
                            tall: true
                            x: 3 + modelData.lane * (column.width - 6) / modelData.lanes
                            y: modelData.from * week.hour + 1
                            width: (column.width - 6) / modelData.lanes - 2
                            height: Math.max(20, (modelData.to - modelData.from) * week.hour - 2)
                        }
                    }
                    Rectangle {
                        visible: !!root.store && root.store.same(column.date, clock.now)
                        y: (clock.now.getHours() + clock.now.getMinutes() / 60) * week.hour
                        width: parent.width
                        height: Theme.lineBold
                        color: Theme.accent
                    }
                }
            }
        }
    }
    Timer { id: clock; property date now: new Date(); interval: 60000; repeat: true; running: root.shown; triggeredOnStart: true; onTriggered: now = new Date() }
    /// The appointments of a day by their hours, those that overlap beside each other
    function lay(events, date) {
        const start = root.plus(date, 0).getTime(), out = events.map(e => {
            const from = Math.max(0, (new Date(e.starts_at).getTime() - start) / 3600000)
            return { event: e, from: from, to: Math.min(24, Math.max(from + 0.4, (new Date(e.ends_at || e.starts_at).getTime() - start) / 3600000)), lane: 0, lanes: 1 }
        })
        let group = [], end = -1
        const close = () => { const n = Math.max(1, ...group.map(g => g.lane + 1)); for (const g of group) g.lanes = n; group = [] }
        for (const e of out) {
            if (e.from >= end) close()
            while (group.some(g => g.lane === e.lane && g.to > e.from)) e.lane++
            group.push(e)
            end = Math.max(end, e.to)
        }
        close()
        return out
    }
    // look: plate because an appointment takes the room of its hours, which a line cannot show
    component Mark: Rectangle {
        id: mark
        property var event
        property bool tall: false
        readonly property color ink: root.tone(event)
        readonly property bool over: event.kind === "event" ? new Date(event.ends_at || event.starts_at) < root.today : event.status === "done"
        radius: Theme.radiusSm
        color: root.app.item === event.key || lit.hovered ? Theme.alpha(ink, 0.34) : Theme.alpha(ink, 0.18)
        opacity: over ? 0.6 : 1
        clip: true
        Rectangle { width: 3; height: parent.height; radius: 1; color: mark.ink }
        HoverHandler { id: lit; cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: root.app.show(mark.event.key) }
        StrixAppFocus { name: mark.event ? mark.event.title : ""; radius: Theme.radiusSm; onPressed: root.app.show(mark.event.key) }
        Column {
            x: 9
            y: mark.tall && mark.height > 30 ? 4 : (mark.height - name.height) / 2
            width: parent.width - x - 4
            Label { id: name; width: parent.width; textStyle: "caption"; elide: Text.ElideRight; wrapMode: mark.height > 50 ? Text.WordWrap : Text.NoWrap; maximumLineCount: Math.max(1, Math.floor((mark.height - 20) / 16)); text: (mark.event.kind !== "event" ? "To do: " : "") + mark.event.title }
            Label { visible: mark.tall && mark.height > 40; width: parent.width; textStyle: "micro"; color: Theme.textMuted; elide: Text.ElideRight; text: Qt.formatTime(new Date(mark.event.starts_at || mark.event.due), "hh:mm") + (mark.event.ends_at ? " to " + Qt.formatTime(new Date(mark.event.ends_at), "hh:mm") : "") }
        }
    }

    // ------------------------------------------------------------------ The month
    Item {
        id: month
        visible: root.view === 1
        anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; topMargin: Theme.space3 }
        clip: true
        // One stop for the keyboard: the arrows go through the days, Return opens the week
        activeFocusOnTab: true
        Keys.onLeftPressed: root.day = root.plus(root.day, -1)
        Keys.onRightPressed: root.day = root.plus(root.day, 1)
        Keys.onUpPressed: root.day = root.plus(root.day, -7)
        Keys.onDownPressed: root.day = root.plus(root.day, 7)
        Keys.onReturnPressed: root.view = 0
        Accessible.name: Qt.formatDate(root.day, "dddd, d MMMM")
        readonly property real cellW: width / 7
        readonly property real cellH: (height - 30) / 6
        Repeater { model: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]; Label { required property string modelData; required property int index; x: index * month.cellW + Theme.space2; y: Theme.space2; textStyle: "caption"; color: Theme.textMuted; text: modelData } }
        Repeater {
            model: 42
            Item {
                id: cell
                required property int index
                readonly property date date: root.plus(root.first, index)
                readonly property var things: root.on(date, true).concat(root.on(date, false))
                readonly property int fit: Math.max(1, Math.floor((height - 30) / 20))
                readonly property bool now: root.store && root.store.same(date, root.today)
                x: index % 7 * month.cellW
                y: 30 + Math.floor(index / 7) * month.cellH
                width: month.cellW
                height: month.cellH
                opacity: date.getMonth() === root.day.getMonth() ? 1 : 0.45
                readonly property bool picked: root.store && root.store.same(date, root.day)
                Rectangle {
                    anchors.fill: parent
                    color: cell.picked ? Theme.alpha(Theme.surfaceRaised, 0.7) : "transparent"
                    border { width: Theme.lineBold; color: cell.picked && month.activeFocus ? Theme.focus : "transparent" }
                }
                Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
                Rectangle { visible: cell.index % 7 > 0; width: Theme.lineHair; height: parent.height; color: Theme.border }
                TapHandler { onTapped: root.day = cell.date; onDoubleTapped: { root.day = cell.date; root.view = 0 } }
                Accessible.role: Accessible.Button
                Accessible.name: Qt.formatDate(cell.date, "dddd, d MMMM")
                Accessible.onPressAction: root.day = cell.date
                Label { x: Theme.space2; y: Theme.space1; textStyle: cell.now ? "label" : "body"; color: cell.now ? Theme.accentText : Theme.textMuted; text: cell.date.getDate() }
                Column {
                    y: 26
                    x: 3
                    spacing: 2
                    Repeater { model: cell.things.slice(0, cell.things.length > cell.fit ? cell.fit - 1 : cell.fit); Mark { required property var modelData; event: modelData; width: cell.width - 6; height: 18 } }
                    Label { visible: cell.things.length > cell.fit; leftPadding: Theme.space2; textStyle: "micro"; color: Theme.textMuted; text: (cell.things.length - cell.fit + 1) + " more" }
                }
            }
        }
    }

    // ------------------------------------------------------------------ The list
    Item {
        visible: root.view === 2
        anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; topMargin: Theme.space5 }
        Flickable {
            anchors { fill: parent; leftMargin: -Theme.space2; rightMargin: -Theme.space2 }
            contentHeight: comes.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Agenda {
                id: comes
                width: Math.min(parent.width, 720)
                // Its line stands in the first day of the list, so only where that is today
                now: days.length > 0 && days[0].title === "Today" ? Qt.formatTime(clock.now, "hh:mm") : ""
                days: {
                    const out = []
                    for (let i = 0; i < 28; i++) {
                        const d = root.plus(root.monday, i), things = root.on(d, true).concat(root.on(d, false))
                        if (things.length > 0) out.push({ title: root.store.away(d) === 0 ? "Today" : Qt.formatDate(d, "dddd"), note: Qt.formatDate(d, "d MMMM"), events: things.map(e => ({ time: e.kind !== "event" || e.all_day ? "all day" : Qt.formatTime(new Date(e.starts_at), "hh:mm"), allDay: e.kind !== "event" || !!e.all_day, title: e.title, note: e.kind !== "event" ? "To-do" : (e.tags || []).join(", "), color: root.tone(e), past: new Date(e.ends_at || e.starts_at || e.due) < root.today, key: e.key })) })
                    }
                    return out
                }
                onActivated: event => root.app.show(event.key)
            }
            Label { visible: comes.days.length === 0; x: Theme.space2; color: Theme.textMuted; text: "Nothing is planned in these four weeks." }
        }
    }
}
