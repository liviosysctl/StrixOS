// The open to-dos of the Strix app. One ticked off stays, struck through, for a few seconds, so a
// slip can be taken back.
pragma Singleton
import QtQuick
import qs
import "../../ApDue.js" as Due

Reader {
    id: root

    /// { key, title, due (a date or null), list, late }, what is due first at the top
    property var open: []
    property bool loaded: false
    /// Ticked off a moment ago, by key
    property var ticked: ({})
    readonly property string state: Lab.state === "ready" ? (loaded ? "ready" : "looking") : Lab.state
    readonly property int left: open.filter(t => !ticked[t.key]).length

    /// What went wrong with the last change, for a few seconds
    property string trouble: ""
    Timer { id: calm; interval: 8000; onTriggered: root.trouble = "" }
    function fail(words) { root.trouble = words; calm.restart() }

    function load() {
        Lab.call("items", { kind: "todo", status: "open", limit: 100 }, r => {
            if (!r) return
            const now = new Date()
            const list = r.map(t => {
                const due = t.due ? new Date(t.due) : null
                return { key: t.key, title: t.title, due: due, list: t.list || "", late: Due.overdue(t.due, now) }
            })
            // A stable order: by day, those without one last, as the app gave them within a day
            list.forEach((t, i) => t.at = i)
            list.sort((a, b) => (a.due ? a.due.getTime() : 9e15) - (b.due ? b.due.getTime() : 9e15) || a.at - b.at)
            root.loaded = true
            // One ticked off stands where it stood until its few seconds are over
            for (const t of root.open) if (root.ticked[t.key] && !list.some(x => x.key === t.key)) list.splice(Math.min(list.length, root.open.indexOf(t)), 0, t)
            if (JSON.stringify(list) !== JSON.stringify(root.open)) root.open = list
        })
    }
    function mark(key, on) {
        const next = Object.assign({}, root.ticked)
        if (on) next[key] = true; else delete next[key]
        root.ticked = next
    }
    function tick(key) {
        const on = !root.ticked[key]
        root.mark(key, on)
        if (on) Sounds.play("done")
        Lab.call("item_update", { key: key, status: on ? "done" : "open" }, r => {
            if (r !== null) return
            root.mark(key, !on)
            root.fail("Not saved, try again")
        })
        away.restart()
    }
    /// `done(true)` once the app has it
    function add(title, done) {
        if (title.trim() === "") return
        Lab.call("item_create", { kind: "todo", title: title.trim() }, r => {
            if (r === null) root.fail("Not saved, try again"); else { Sounds.play("add"); root.load() }
            done(r !== null)
        })
    }

    // Those ticked off go a while after the last tick
    Timer {
        id: away
        interval: 6000
        onTriggered: {
            root.open = root.open.filter(t => !root.ticked[t.key])
            root.ticked = ({})
            root.load()
        }
    }
    Use { of: Lab; when: root.on }
    Timer { interval: 120000; running: root.on && Lab.ready; repeat: true; triggeredOnStart: true; onTriggered: root.load() }
}
