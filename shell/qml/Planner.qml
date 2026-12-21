// Strix, the first version of the app on the PC: a window with the calendar on the left and the
// to-dos on the right, both from the backend of the Strix app through strix-assistant (Backend
// "assistant"). A first cut to try the calendar and the to-dos; the real app comes later.
//
// Calendar: the month, a click picks a day; under it the seven days from there (Agenda). The field
// adds an event on the picked day: "10:00 Dentist" at ten for an hour, "Holiday" for the whole day.
// To-dos: open or done; a tick moves one over, the bin deletes it; the field adds one, "!fri"
// or "!2026-12-24" at the end gives it a due date.
// Opened by strix-planner (ipc: planner open), from Search as "Strix" among the apps.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    property bool used: false
    property var status: null
    readonly property bool signedIn: root.status !== null && root.status.signed_in === true

    property date day: new Date()
    property var events: []
    property int todoView: 0
    property var todos: []
    property string error: ""

    function show() {
        root.used = true
        root.open = true
        root.refresh()
    }

    function refresh() {
        root.error = ""
        assistant.call("status", {}, s => {
            root.status = s
            if (!s.signed_in) return
            root.loadEvents()
            root.loadTodos()
        })
    }

    function startOf(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
    function addDays(d, n) { const c = new Date(d); c.setDate(c.getDate() + n); return c }

    function loadEvents() {
        const from = root.startOf(root.day)
        assistant.call("calendar", { from: from.toISOString(), to: root.addDays(from, 7).toISOString() }, r => root.events = r || [])
    }
    onDayChanged: if (root.signedIn) root.loadEvents()

    /// The seven days from the picked one, for Agenda
    readonly property var days: {
        const out = []
        const first = root.startOf(root.day)
        const now = new Date()
        for (let i = 0; i < 7; i++) {
            const d = root.addDays(first, i)
            const next = root.addDays(d, 1)
            const list = root.events.filter(e => {
                const s = new Date(e.starts_at || e.due)
                return s >= d && s < next
            }).sort((a, b) => new Date(a.starts_at || a.due) - new Date(b.starts_at || b.due))
            out.push({
                title: i === 0 && root.startOf(now).getTime() === d.getTime() ? "Today" : Qt.formatDate(d, "dddd"),
                note: Qt.formatDate(d, "d MMMM"),
                events: list.map(e => ({
                    time: e.all_day ? "all day" : Qt.formatTime(new Date(e.starts_at || e.due), "hh:mm"),
                    title: e.title,
                    note: (e.tags || []).join(", "),
                    color: (e.tags || []).indexOf("Rechnung") >= 0 ? Theme.chart3 : Theme.chart2,
                    past: new Date(e.ends_at || e.starts_at || e.due) < now,
                    key: e.key
                }))
            })
        }
        return out
    }

    /// "10:00 Dentist" at ten for an hour on the picked day, else the whole day
    function addEvent(text) {
        text = text.trim()
        if (text === "") return
        const m = text.match(/^(\d{1,2})[:.](\d{2})\s+(.+)$/)
        const d = root.startOf(root.day)
        let item
        if (m) {
            const start = new Date(d.getFullYear(), d.getMonth(), d.getDate(), +m[1], +m[2])
            item = { kind: "event", title: m[3], starts_at: start.toISOString(), ends_at: new Date(start.getTime() + 3600000).toISOString() }
        } else {
            item = { kind: "event", title: text, all_day: true, starts_at: d.toISOString(), ends_at: root.addDays(d, 1).toISOString() }
        }
        assistant.call("item_create", item, () => root.loadEvents())
    }

    function loadTodos() {
        assistant.call("items", { kind: "todo", status: root.todoView === 0 ? "open" : "done", limit: 200 }, r => root.todos = r || [])
    }
    onTodoViewChanged: if (root.signedIn) root.loadTodos()

    /// "Call the bank !fri" or "… !2026-12-24": the due date at nine in the morning
    function addTodo(text) {
        text = text.trim()
        if (text === "") return
        const item = { kind: "todo", title: text }
        const m = text.match(/^(.*?)\s+!(\S+)$/)
        if (m) {
            const due = root.parseDay(m[2])
            if (due) {
                item.title = m[1]
                due.setHours(9, 0, 0, 0)
                item.due = due.toISOString()
            }
        }
        assistant.call("item_create", item, () => root.loadTodos())
    }
    function parseDay(word) {
        const w = word.toLowerCase()
        const today = root.startOf(new Date())
        if (w === "today") return today
        if (w === "tomorrow") return root.addDays(today, 1)
        const names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        const n = names.indexOf(w.slice(0, 3))
        if (n >= 0) return root.addDays(today, ((n - today.getDay() + 7) % 7) || 7)
        const iso = w.match(/^(\d{4})-(\d{2})-(\d{2})$/)
        if (iso) return new Date(+iso[1], +iso[2] - 1, +iso[3])
        return null
    }
    function setDone(key, done) {
        if (done) Sounds.play("done")
        root.todos = root.todos.filter(t => t.key !== key)
        assistant.call("item_update", { key: key, status: done ? "done" : "open" }, () => {})
    }
    function remove(key) {
        root.todos = root.todos.filter(t => t.key !== key)
        assistant.call("item_delete", { key: key }, () => {})
    }

    Backend {
        id: assistant
        service: "assistant"
        onFailed: (method, message) => { root.error = message; console.warn("Strix planner: " + method + ": " + message) }
    }

    IpcHandler {
        target: "planner"
        function open(): void { root.show() }
        function isOpen(): bool { return root.open }
    }

    LazyLoader {
        active: root.used

        FloatingWindow {
            visible: root.open
            title: "Strix"
            implicitWidth: 1080
            implicitHeight: 760
            color: Theme.smoke(Theme.background)
            onVisibleChanged: if (!visible) root.open = false

            Stage {
                anchors.fill: parent

                // Signed out: the sign-in lives in the sidebar
                EmptyState {
                    visible: root.status !== null && !root.signedIn
                    anchors.centerIn: parent
                    width: 420
                    title: "Not signed in to the homelab."
                    text: "Sign in once in the sidebar of GLaDOS; this window follows."
                    action: "Open the sidebar"
                    onTriggered: Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "assistant", "toggle"])
                }

                Row {
                    visible: root.signedIn
                    anchors { fill: parent; margins: Theme.space5 }
                    spacing: Theme.space5

                    // ------------------------------------------------ Calendar
                    Surface {
                        width: (parent.width - parent.spacing) * 0.55
                        height: parent.height
                        elevation: "none"
                        inset: Theme.space4

                        Column {
                            id: calHead
                            x: Theme.space4
                            y: Theme.space4
                            width: parent.width - 2 * Theme.space4
                            spacing: Theme.space3
                            Label { textStyle: "title"; color: Theme.accentText; text: "Calendar" }
                            Calendar {
                                width: parent.width
                                today: new Date()
                                onPicked: d => root.day = d
                            }
                            TextField {
                                width: parent.width
                                placeholderText: "On " + Qt.formatDate(root.day, "ddd d MMM") + ": \"10:00 Dentist\" or \"Holiday\""
                                onAccepted: { root.addEvent(text); text = "" }
                            }
                        }
                        Flickable {
                            anchors { top: calHead.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space4 }
                            contentHeight: agenda.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            Agenda {
                                id: agenda
                                width: parent.width
                                days: root.days
                                now: Qt.formatTime(new Date(), "hh:mm")
                            }
                        }
                    }

                    // ------------------------------------------------ To-dos
                    Surface {
                        width: (parent.width - parent.spacing) * 0.45
                        height: parent.height
                        elevation: "none"
                        inset: Theme.space4

                        Column {
                            id: todoHead
                            x: Theme.space4
                            y: Theme.space4
                            width: parent.width - 2 * Theme.space4
                            spacing: Theme.space3
                            Label { textStyle: "title"; color: Theme.accentText; text: "To-dos" }
                            Segmented {
                                width: parent.width
                                model: ["Open", "Done"]
                                currentIndex: root.todoView
                                onActivated: index => root.todoView = index
                            }
                            TextField {
                                width: parent.width
                                visible: root.todoView === 0
                                placeholderText: "A new to-do, \"!fri\" for a due date"
                                onAccepted: { root.addTodo(text); text = "" }
                            }
                            Label {
                                width: parent.width
                                visible: root.error !== ""
                                wrapMode: Text.WordWrap
                                textStyle: "caption"
                                color: Theme.error
                                text: root.error
                            }
                        }
                        Flickable {
                            anchors { top: todoHead.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space4 }
                            contentHeight: todoColumn.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            Column {
                                id: todoColumn
                                width: parent.width
                                spacing: Theme.space2
                                Label {
                                    visible: root.todos.length === 0
                                    textStyle: "body"
                                    color: Theme.textMuted
                                    text: root.todoView === 0 ? "Nothing open." : "Nothing done yet."
                                }
                                Repeater {
                                    model: root.todos
                                    Item {
                                        id: todo
                                        required property var modelData
                                        readonly property bool late: root.todoView === 0 && modelData.due && new Date(modelData.due) < new Date()
                                        width: todoColumn.width
                                        height: Math.max(texts.implicitHeight, bin.height)
                                        CheckBox {
                                            id: tick
                                            anchors.verticalCenter: parent.verticalCenter
                                            checked: root.todoView === 1
                                            onToggled: root.setDone(todo.modelData.key, checked)
                                        }
                                        Column {
                                            id: texts
                                            anchors { left: tick.right; right: bin.left; leftMargin: Theme.space2; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
                                            Label {
                                                width: parent.width
                                                wrapMode: Text.WordWrap
                                                textStyle: "body"
                                                color: root.todoView === 0 ? Theme.text : Theme.textMuted
                                                text: todo.modelData.title
                                            }
                                            Label {
                                                visible: text !== ""
                                                textStyle: "caption"
                                                color: todo.late ? Theme.error : Theme.textFaint
                                                text: [todo.modelData.due ? "due " + Qt.formatDateTime(new Date(todo.modelData.due), "ddd d MMM") : "",
                                                       todo.modelData.list || "", todo.modelData.key].filter(s => s).join(" · ")
                                            }
                                            // One of the staff filed it
                                            StaffByline { who: Staff.writer(todo.modelData.created_by || "") }
                                        }
                                        IconButton {
                                            id: bin
                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                            iconName: "trash-2"
                                            onClicked: root.remove(todo.modelData.key)
                                            ToolTip { text: "Delete"; visible: bin.hovered }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
