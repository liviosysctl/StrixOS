// What the Strix app knows (StrixApp): the to-dos, the calendar, the tickets, the notes, the docs
// and the homelab, all from the backend of the Strix app through strix-assistant, which holds the
// sign-in. The views ask here and show what is there; a view that is opened again reads anew and
// shows the last state meanwhile. What went wrong is kept by what was asked for (`trouble`), so a
// page of the docs that cannot be read does not say that the to-dos are gone.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix.Shell
import "ApDue.js" as Due

Item {
    id: root

    // ------------------------------------------------------------------ The line to the assistant
    /// null until the service answered, { signed_in, user, login } then
    property var status: null
    readonly property bool there: backend.connected
    readonly property bool signedIn: root.status !== null && root.status.signed_in === true
    property var login: null
    /// What was asked and could not be answered: { method: words }
    property var trouble: ({})
    /// When the backend last answered
    property date fresh: new Date()

    function call(method, params, done) {
        backend.call(method, params || {}, r => {
            root.fresh = new Date()
            if (root.trouble[method]) { const t = Object.assign({}, root.trouble); delete t[method]; root.trouble = t }
            if (done) done(r)
        })
    }
    Backend {
        id: backend
        service: "assistant"
        onFailed: (method, message) => {
            root.trouble = Object.assign({}, root.trouble, { [method]: root.plain(message) })
            root.failed(method, root.plain(message))
        }
        onConnectedChanged: if (connected) root.start()
    }
    signal failed(string method, string message)
    /// Something that was changed did not reach the homelab; a new thing says it at its own field
    signal unsaved(string message)
    onFailed: (method, message) => {
        if (["item_update", "item_delete", "link", "unlink", "incident_resolve", "ack"].indexOf(method) < 0) return
        root.unsaved(message)
        // The lists had shown it as if it had worked
        root.refresh()
        if (root.tickets.length > 0) root.loadTickets()
        if (root.notes.length > 0) root.loadNotes()
    }
    /// The words of an error without where in the program it happened
    function plain(message) {
        const m = String(message)
        return /not connected/.test(m) ? "The assistant of this computer does not answer."
            : /unknown method/.test(m) ? "This needs a newer assistant: update Strix."
            : /(timed? ?out|connect|dns|unreachable)/i.test(m) ? "The homelab does not answer." : m
    }

    property bool open: false
    onOpenChanged: if (open) root.start()
    function start() {
        if (!root.open) return
        root.call("status", {}, s => {
            root.status = s
            root.login = s.signed_in ? null : s.login || root.login
            if (s.signed_in) root.refresh()
        })
    }
    /// What more than one view shows; the rest is read by its view
    function refresh() {
        root.loadTodos(); root.loadEvents(); root.loadMachines(); root.loadIncidents(); root.loadMessages()
    }
    Timer { interval: 60000; repeat: true; running: root.open && root.signedIn; onTriggered: root.refresh() }

    function signIn() {
        root.call("login", {}, r => {
            if (r && r.code) {
                root.login = r
                Quickshell.execDetached(["xdg-open", r.url_complete || r.url])
                wait.restart()
            } else root.status = r
        })
    }
    // The sign-in finishes in the browser; the window looks until it has
    Timer { id: wait; interval: 3000; repeat: true; onTriggered: if (root.signedIn || !root.open) stop(); else root.start() }
    /// The service is not running: starts it, the line comes back by itself
    function wake() { Quickshell.execDetached(["systemctl", "--user", "start", "strix-assistant.service"]) }

    // ------------------------------------------------------------------ The things of the backend
    property var todos: []
    property var done: []
    property var notes: []
    property var tickets: []
    property var incidents: []
    property var projects: []
    property var machines: []
    /// The machines have been read: none is then really none
    property bool counted: false
    property var messages: []
    property var repos: []
    property var docs: []
    /// The appointments and due to-dos from `from` on, and for how long they were read
    property var events: []
    property date from: root.day(new Date(), -7)
    property date to: root.day(new Date(), 28)

    readonly property var lists: ({ todo: "todos", note: "notes", ticket: "tickets", incident: "incidents", project: "projects" })
    function loadTodos() { root.call("items", { kind: "todo", status: "open", limit: 300 }, r => root.todos = r || []) }
    function loadDone() { root.call("items", { kind: "todo", status: "done", limit: 100 }, r => root.done = r || []) }
    function loadNotes() { root.call("items", { kind: "note", limit: 300 }, r => root.notes = r || []) }
    function loadTickets() { root.call("items", { kind: "ticket", limit: 300 }, r => root.tickets = r || []) }
    function loadIncidents() { root.call("items", { kind: "incident", limit: 200 }, r => root.incidents = r || []) }
    function loadProjects() { root.call("items", { kind: "project", limit: 100 }, r => root.projects = r || []) }
    function loadMachines() { root.call("homelab", {}, r => { root.machines = (r || []).filter(m => m.status !== "retired"); root.counted = true }) }
    function loadMessages() { root.call("messages", { limit: 80 }, r => { root.messages = r || []; Staff.waiting = root.messages.filter(m => !m.acked_at) }) }
    function loadRepos() { root.call("git", {}, r => root.repos = r || []) }
    function loadDocs() { root.call("docs", {}, r => root.docs = r || []) }
    function loadEvents() { root.call("calendar", { from: root.from.toISOString(), to: root.to.toISOString() }, r => root.events = r || []) }
    /// Reads the calendar as far as a view looks
    function reach(from, to) {
        if (from >= root.from && to <= root.to) return
        root.from = from < root.from ? from : root.from
        root.to = to > root.to ? to : root.to
        root.loadEvents()
    }
    /// The list a thing stands in is read again
    function again(kind) {
        if (kind === "todo") { root.loadTodos(); root.loadEvents() }
        else if (kind === "event") root.loadEvents()
        else if (kind === "note") root.loadNotes()
        else if (kind === "ticket") root.loadTickets()
        else if (kind === "incident") root.loadIncidents()
        else if (kind === "project") root.loadProjects()
        else if (kind === "asset") root.loadMachines()
    }
    function create(item, done) { root.call("item_create", item, r => { root.again(item.kind); if (done) done(r) }) }
    function change(key, patch, done) { root.call("item_update", Object.assign({ key: key }, patch), r => { root.again(root.kindOf(key)); root.changed(key); if (done) done(r) }) }
    function remove(key, done) { root.call("item_delete", { key: key }, r => { root.again(root.kindOf(key)); if (done) done(r) }) }
    signal changed(string key)

    function ack(id) {
        root.messages = root.messages.map(m => m.id === id ? Object.assign({}, m, { acked_at: new Date().toISOString() }) : m)
        Staff.acknowledged(id)
        root.call("ack", { id: id })
    }

    // ------------------------------------------------------------------ What things are
    readonly property var kinds: ({
        todo: { name: "To-do", icon: "check" }, note: { name: "Note", icon: "file-text" }, event: { name: "Appointment", icon: "calendar" },
        ticket: { name: "Ticket", icon: "ticket" }, incident: { name: "Incident", icon: "circle-alert" },
        project: { name: "Project", icon: "folder" }, asset: { name: "Machine", icon: "server" }
    })
    function kindOf(key) { return ({ TODO: "todo", NOTE: "note", EVT: "event", TKT: "ticket", INC: "incident", PRJ: "project", AST: "asset" })[String(key).split("-")[0]] || "" }
    function icon(kind) { return (root.kinds[kind] || { icon: "file" }).icon }
    readonly property var states: ({
        todo: [["open", "Open"], ["done", "Done"]], ticket: [["open", "Open"], ["progress", "In progress"], ["waiting", "Waiting"], ["done", "Done"]],
        incident: [["open", "Open"], ["resolved", "Resolved"], ["confirmed", "Confirmed"]], project: [["open", "Open"], ["done", "Done"]]
    })
    function state(kind, status) { const s = (root.states[kind] || []).find(e => e[0] === status); return s ? s[1] : status }
    function machine(name) { return root.machines.find(m => ((m.data || {}).name || m.title) === name) || null }
    /// up, down, planned, or not watched
    function health(m) { return m.status === "planned" ? "planned" : !m.monitoring ? "not watched" : m.monitoring.status }
    readonly property var down: root.machines.filter(m => root.health(m) === "down")
    readonly property var unread: root.messages.filter(m => !m.acked_at)
    readonly property var wrong: root.incidents.filter(i => i.status === "open")

    // ------------------------------------------------------------------ Days and hours in words
    function day(d, plus) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + (plus || 0)) }
    function same(a, b) { return root.day(a).getTime() === root.day(b).getTime() }
    /// How many days from today
    function away(d) { return Math.round((root.day(new Date(d)) - root.day(new Date())) / 86400000) }
    /// "Today", "Tomorrow", "Fri 24 Dec"; with the hour where it has one that says something
    function when(iso, hour) {
        if (!iso) return ""
        const d = new Date(iso), n = root.away(d)
        const date = n === 0 ? "Today" : n === 1 ? "Tomorrow" : n === -1 ? "Yesterday"
            : Qt.formatDate(d, d.getFullYear() === new Date().getFullYear() ? "ddd d MMM" : "ddd d MMM yyyy")
        return hour ? date + ", " + Qt.formatTime(d, "hh:mm") : date
    }
    function ago(iso) {
        const s = (Date.now() - new Date(iso).getTime()) / 1000
        if (!(s >= 0)) return ""
        return s < 90 ? "just now" : s < 5400 ? Math.round(s / 60) + " min ago" : s < 86400 ? Math.round(s / 3600) + " h ago" : root.when(iso)
    }
    /// "fri", "tomorrow", "24.12.", "2026-12-24" as a day, or null
    function parseDay(word) {
        const w = String(word).toLowerCase(), today = root.day(new Date())
        if (w === "today") return today
        if (w === "tomorrow") return root.day(today, 1)
        const n = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].indexOf(w.slice(0, 3))
        if (n >= 0 && /^[a-z]+$/.test(w) && ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"][n].startsWith(w)) return root.day(today, ((n - today.getDay() + 7) % 7) || 7)
        const iso = w.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
        if (iso) return new Date(+iso[1], +iso[2] - 1, +iso[3])
        const short = w.match(/^(\d{1,2})\.(\d{1,2})\.(\d{4})?$/)
        if (!short) return null
        const d = new Date(short[3] ? +short[3] : today.getFullYear(), +short[2] - 1, +short[1])
        return !short[3] && d < today ? new Date(d.getFullYear() + 1, d.getMonth(), d.getDate()) : d
    }
    /// "Call the bank !fri #home" as a to-do: the day after the mark, the list after the hash
    function parseTodo(text) {
        const item = { kind: "todo" }
        let t = " " + text.trim()
        t = t.replace(/\s!(\S+)/, (all, w) => { const d = root.parseDay(w); if (!d) return all; item.due = Due.endOf(d).toISOString(); return "" })
        t = t.replace(/\s#([\w-]+)/, (all, w) => { item.list = w; return "" })
        item.title = t.trim()
        return item
    }
    /// "10:00-11:30 Dentist", "fri 14:00 Physics", "Holiday" as an appointment on `on`
    function parseEvent(text, on) {
        let t = text.trim(), d = root.day(on)
        const first = t.split(/\s+/)[0], named = t.indexOf(" ") > 0 ? root.parseDay(first) : null
        if (named) { d = named; t = t.slice(first.length).trim() }
        const m = t.match(/^(\d{1,2})[:.](\d{2})(?:\s*[-–]\s*(\d{1,2})[:.](\d{2}))?\s+(.+)$/)
        if (!m) return { kind: "event", title: t, all_day: true, starts_at: d.toISOString(), ends_at: root.day(d, 1).toISOString() }
        const start = new Date(d.getFullYear(), d.getMonth(), d.getDate(), +m[1], +m[2])
        let end = m[3] ? new Date(d.getFullYear(), d.getMonth(), d.getDate(), +m[3], +m[4]) : new Date(start.getTime() + 3600000)
        if (end <= start) end = new Date(end.getTime() + 86400000)
        return { kind: "event", title: m[5], starts_at: start.toISOString(), ends_at: end.toISOString() }
    }
}
