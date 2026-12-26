// The first part of the Strix app: what today asks. The appointments of today and tomorrow, the
// to-dos that are due, what is wrong in the homelab, and what it reported and nobody has read.
import QtQuick
import Strix

Item {
    id: root

    property var app
    property bool shown: false
    /// What Page Up and Page Down turn
    readonly property Item scroller: flick
    readonly property var store: app ? app.store : null
    readonly property bool wide: width >= 860
    /// Three columns: the messages have their own
    readonly property bool wider: width >= 1140
    readonly property real part: (flick.room - 2 * Theme.space6) / 3

    readonly property var due: !store ? [] : store.todos.filter(t => t.due && store.away(t.due) <= 0).sort((a, b) => new Date(a.due) - new Date(b.due))
    readonly property var next: !store ? [] : store.todos.filter(t => t.due && store.away(t.due) > 0 && store.away(t.due) <= 7).sort((a, b) => new Date(a.due) - new Date(b.due))
    function events(n) {
        const d = root.store.day(new Date(), n), now = new Date()
        return root.store.events.filter(e => e.kind === "event" && root.store.same(new Date(e.starts_at), d)).sort((a, b) => (b.all_day ? 1 : 0) - (a.all_day ? 1 : 0) || new Date(a.starts_at) - new Date(b.starts_at))
            .map(e => ({ time: e.all_day ? "all day" : Qt.formatTime(new Date(e.starts_at), "hh:mm"), allDay: e.all_day, title: e.title, note: (e.tags || []).join(", "), color: Theme.chart2, past: !e.all_day && new Date(e.ends_at || e.starts_at) < now, key: e.key }))
    }
    readonly property var days: !store ? [] : [
        { title: "Today", note: Qt.formatDate(new Date(), "d MMMM"), events: events(0) },
        { title: "Tomorrow", note: Qt.formatDate(store.day(new Date(), 1), "d MMMM"), events: events(1) }
    ].filter((d, i) => i === 0 || d.events.length > 0)
    /// Everything that is wrong, the machines and the incidents that are open
    readonly property var wrong: !store ? [] : store.wrong.map(i => ({ icon: "circle-alert", title: i.title, note: i.key + ", " + store.ago(i.updated_at), key: i.key }))
        .concat(store.down.filter(m => !store.wrong.some(i => i.title.indexOf(m.title) >= 0)).map(m => ({ icon: "server", title: m.title + " is down", note: (m.data || {}).vlan || "", key: m.key })))

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        reading: Qt.formatDate(new Date(), "dddd")
        caption: Qt.formatDate(new Date(), "d MMMM yyyy")
    }

    Flickable {
        id: flick
        // The light of a row reaches a little past its words
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: -Theme.space2; rightMargin: -Theme.space2; topMargin: Theme.space5 }
        readonly property real room: width - 2 * Theme.space2
        contentHeight: Math.max(first.height, third.height, root.wide ? second.height : first.height + second.height + Theme.space6)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: first
            x: Theme.space2
            width: root.wider ? root.part : root.wide ? (flick.room - Theme.space6) * 0.52 : flick.room
            spacing: Theme.space6
            StrixAppGroup {
                title: "Appointments"
                Agenda { x: -Theme.space2; width: parent.width + 2 * Theme.space2; days: root.days; now: Qt.formatTime(new Date(), "hh:mm"); onActivated: event => root.app.show(event.key) }
                Label { visible: root.days.length > 0 && root.days[0].events.length === 0; color: Theme.textMuted; text: "Nothing is planned today." }
            }
            StrixAppGroup {
                parent: root.wider ? third : first
                title: "Messages"
                gap: Theme.space4
                note: root.store && root.store.unread.length > 0 ? root.store.unread.length + " not read" : ""
                Label { visible: !!root.store && root.store.unread.length === 0; color: Theme.textMuted; text: "Everything is read." }
                Repeater {
                    model: root.store ? root.store.unread.slice(0, 4) : []
                    StrixAppMessage { required property var modelData; width: parent.width; app: root.app; message: modelData; brief: true }
                }
            }
        }
        Column {
            id: second
            x: Theme.space2 + (root.wide ? first.width + Theme.space6 : 0)
            y: root.wide ? 0 : first.height + Theme.space6
            width: root.wider ? root.part : root.wide ? flick.room - first.width - Theme.space6 : flick.room
            spacing: Theme.space6
            StrixAppGroup {
                title: "To do"
                note: root.due.length > 0 ? root.due.length + " due" : ""
                Label { visible: root.due.length + root.next.length === 0; color: Theme.textMuted; text: "Nothing is due this week." }
                Repeater {
                    model: root.due.concat(root.next).slice(0, 9)
                    StrixAppTodo { required property var modelData; width: parent.width; app: root.app; todo: modelData; onTicked: root.store.change(modelData.key, { status: "done" }) }
                }
            }
            StrixAppGroup {
                title: "Homelab"
                note: root.store ? root.store.machines.filter(m => root.store.health(m) === "up").length + " machines run" : ""
                Label { visible: root.wrong.length === 0; color: Theme.textMuted; text: "Nothing is broken." }
                Repeater {
                    model: root.wrong.slice(0, 6)
                    ListRow { required property var modelData; x: -Theme.space2; width: parent.width + 2 * Theme.space2; iconName: modelData.icon; text: modelData.title; detail: modelData.note; onClicked: root.app.find(modelData.key) }
                }
            }
            StrixAppGroup {
                visible: root.app !== undefined && root.app.recent.length > 0
                title: "Read last"
                Repeater {
                    model: root.app ? root.app.recent.slice(0, 4) : []
                    ListRow { required property var modelData; x: -Theme.space2; width: parent.width + 2 * Theme.space2; text: root.title(modelData.path); detail: modelData.repo.split("/")[1]; onClicked: root.app.read(modelData.repo, modelData.path) }
                }
            }
        }
        // Last, so that the keys come to it last too
        Column { id: third; x: Theme.space2 + 2 * (root.part + Theme.space6); width: root.part; spacing: Theme.space6 }
    }
    function title(path) { return path.split("/").slice(-2).join(" / ").replace(/\.md$/, "").replace(/-/g, " ") }
}
