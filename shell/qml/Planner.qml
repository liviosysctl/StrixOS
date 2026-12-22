// Strix, the first version of the app on the PC: a window with the calendar on the left and the
// to-dos on the right, both from the backend of the Strix app through strix-assistant (Backend
// "assistant"). A first cut to try the calendar and the to-dos; the real app comes later.
//
// Calendar: the month, a click picks a day; under it the seven days from there (Agenda). The field
// adds an event on the picked day: "10:00 Dentist" at ten for an hour, "Holiday" for the whole day.
// A click on an event shows it, with the way to delete it.
// To-dos: open or done; a tick moves one over, the bin deletes it; the field adds one, "!fri"
// or "!2026-12-24" at the end gives it a due date. What is ticked or deleted can be brought back
// for a moment (UndoLine). The two halves are PlannerCalendar and PlannerTodos.
// Esc closes the event, empties the field that is typed in, then closes the window.
// Opened by strix-planner (ipc: planner open), from Search as "Strix" among the apps.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    property bool used: false
    property var status: null
    readonly property bool signedIn: root.status !== null && root.status.signed_in === true
    /// The service did not answer: nothing to show and nothing to wait for
    property bool away: false
    /// The first answer about the to-dos of this view is still on its way
    property bool loading: false
    /// The to-dos could not be read: an empty list means nothing then
    property bool unread: false

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property date now: clock.date

    property date day: new Date()
    property var events: []
    /// The event that was clicked, as Agenda has it
    property var picked: null
    property int todoView: 0
    property var todos: []
    property string error: ""

    function show() {
        root.used = true
        // Open already, maybe on another desktop: the window comes to the front
        if (root.open) Hyprland.dispatch("hl.dsp.focus({ window = \"title:^Strix$\" })")
        root.open = true
        root.refresh()
    }

    function refresh() {
        root.error = ""
        assistant.call("status", {}, s => {
            root.status = s
            root.away = false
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
    onDayChanged: { root.picked = null; if (root.signedIn) root.loadEvents() }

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
                    span: root.span(e),
                    color: (e.tags || []).indexOf("Rechnung") >= 0 ? Theme.chart3 : Theme.chart2,
                    past: new Date(e.ends_at || e.starts_at || e.due) < now,
                    key: e.key
                }))
            })
        }
        return out
    }

    /// When an event is, in words: "Wed 23 Dec, 10:00 to 11:00", "Wed 23 Dec, all day"
    function span(e) {
        const from = new Date(e.starts_at || e.due)
        const day = Qt.formatDate(from, "ddd d MMM")
        if (e.all_day) return day + ", all day"
        return day + ", " + Qt.formatTime(from, "hh:mm") + (e.ends_at ? " to " + Qt.formatTime(new Date(e.ends_at), "hh:mm") : "")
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
        root.create(item, text)
    }
    /// What is being saved, as it was typed: it goes back into its field when that fails
    property var saving: null
    function create(item, text) {
        root.error = ""
        root.saving = { kind: item.kind, text: text }
        assistant.call("item_create", item, () => {
            root.saving = null
            Sounds.play("add")
            if (item.kind === "event") root.loadEvents()
            else root.loadTodos()
        })
    }
    /// Deletes an event once the line that brings it back is gone
    function removeEvent(event) {
        if (!event) return
        Sounds.play("remove")
        root.picked = null
        const before = root.events
        root.events = root.events.filter(e => e.key !== event.key)
        undo.offer("Deleted " + undo.title(event.title), () => root.events = before,
            () => assistant.call("item_delete", { key: event.key }, () => {}))
    }
    /// The line that brings back what was ticked or deleted; the window has it
    property var undo: null

    function loadTodos() {
        const view = root.todoView
        root.loading = true
        assistant.call("items", { kind: "todo", status: view === 0 ? "open" : "done", limit: 200 }, r => {
            if (view !== root.todoView) return
            root.loading = false
            root.unread = false
            root.todos = r || []
        })
    }
    // The other list is another one: what stood there goes at once, not when the answer comes
    onTodoViewChanged: { root.todos = []; if (root.signedIn) root.loadTodos() }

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
        root.create(item, text)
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
    function setDone(todo, done) {
        if (done) Sounds.play("done")
        const before = root.todos
        const view = root.todoView
        root.error = ""
        root.todos = root.todos.filter(t => t.key !== todo.key)
        assistant.call("item_update", { key: todo.key, status: done ? "done" : "open" }, () => {})
        undo.offer((done ? "Done: " : "Open again: ") + undo.title(todo.title), () => {
            if (view === root.todoView) root.todos = before
            assistant.call("item_update", { key: todo.key, status: done ? "open" : "done" }, () => {})
        })
    }
    function removeTodo(todo) {
        Sounds.play("remove")
        const before = root.todos
        const view = root.todoView
        root.error = ""
        root.todos = root.todos.filter(t => t.key !== todo.key)
        undo.offer("Deleted " + undo.title(todo.title), () => { if (view === root.todoView) root.todos = before },
            () => assistant.call("item_delete", { key: todo.key }, () => {}))
    }

    /// A call that did not work. What the owner did is heard and put back; what the window only
    /// wanted to read is said
    function fail(method, message) {
        console.warn("Strix planner: " + method + ": " + message)
        root.loading = false
        if (method === "status") {
            root.away = root.status === null
            return
        }
        root.error = message
        if (method === "items") root.unread = true
        if (method.startsWith("item_")) Sounds.play("error")
        if (method === "item_create" && root.saving) {
            root.gaveBack(root.saving.kind, root.saving.text)
            root.saving = null
        } else if (method === "item_update" || method === "item_delete") {
            root.loadTodos()
            root.loadEvents()
        }
    }
    signal gaveBack(string kind, string text)

    Backend {
        id: assistant
        service: "assistant"
        onFailed: (method, message) => root.fail(method, message)
        // It came (back) while the window waits for it
        onConnectedChanged: if (connected && root.open) root.refresh()
    }

    IpcHandler {
        target: "planner"
        function open(): void { root.show() }
        function toggle(): void { if (root.open) root.open = false; else root.show() }
        function close(): void { root.open = false }
        function isOpen(): bool { return root.open }
    }

    // Closed for a while, the window goes and its memory with it. Not while a text stands in a field
    // or waits to be saved: that would be lost
    property bool drafted: false
    Timer {
        interval: 300000
        repeat: true
        running: root.used && !root.open
        onTriggered: if (!root.drafted && root.saving === null) root.used = false
    }
    // Built or not, Front can open it
    Component.onCompleted: Front.offer("planner", () => root.show())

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
                id: stage
                anchors.fill: parent
                // Back at the window after a while: what changed elsewhere meanwhile is read
                readonly property bool front: Window.active
                onFrontChanged: if (front && root.signedIn && !todos.undo.shown) root.refresh()

                WayOut {
                    name: "planner"
                    open: root.open
                    floats: false
                    first: !root.signedIn ? null : root.todoView === 0 ? todos.field.field : calendar.field.field
                    onAsked: root.show()
                    onDismissed: root.open = false
                }
                StepBack { when: root.open && root.picked !== null; onTaken: root.picked = null }
                StepBack { field: calendar.field.field }
                StepBack { field: todos.field.field }

                Binding { target: root; property: "undo"; value: todos.undo }
                Binding { target: root; property: "drafted"; value: calendar.field.text !== "" || todos.field.text !== "" }
                Connections {
                    target: root
                    function onGaveBack(kind, text) { (kind === "event" ? calendar : todos).giveBack(text) }
                }

                // Nothing yet, nobody there, or signed out: the sign-in lives in the sidebar
                Label {
                    visible: root.status === null && !root.away
                    anchors.centerIn: parent
                    textStyle: "aside"
                    color: Theme.textMuted
                    text: "One moment."
                }
                EmptyState {
                    visible: root.away || root.status !== null && !root.signedIn
                    anchors.centerIn: parent
                    width: 420
                    title: root.away ? "The link to the homelab does not run." : "Not signed in to the homelab."
                    text: root.away ? "The window fills by itself as soon as it does (strix-assistant)."
                        : "Sign in once in the sidebar of GLaDOS; this window follows."
                    action: root.away ? "Try again" : "Open the sidebar"
                    onTriggered: {
                        if (root.away) root.refresh()
                        else Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "assistant", "toggle"])
                    }
                }

                Label {
                    id: wrong
                    visible: root.error !== "" && root.signedIn
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.space5; rightMargin: Theme.space5; topMargin: Theme.space2 }
                    elide: Text.ElideRight
                    textStyle: "caption"
                    color: Theme.error
                    text: "That did not work: " + root.error
                }
                Row {
                    visible: root.signedIn
                    anchors { fill: parent; margins: Theme.space5; topMargin: wrong.visible ? Theme.space2 + wrong.height + Theme.space2 : Theme.space5 }
                    spacing: Theme.space5
                    PlannerCalendar {
                        id: calendar
                        app: root
                        width: (parent.width - parent.spacing) * 0.55
                        height: parent.height
                    }
                    PlannerTodos {
                        id: todos
                        app: root
                        width: (parent.width - parent.spacing) * 0.45
                        height: parent.height
                    }
                }
            }
        }
    }
}
