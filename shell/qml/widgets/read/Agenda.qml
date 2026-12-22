// The events of the calendar of the Strix app, for the next events and for the marks in the month:
// this month and the next one, and further where somebody turned the pages to.
pragma Singleton
import QtQuick
import Quickshell

Reader {
    id: root

    /// { key, title, start, end (dates), all (the whole day), tags }, by their start
    property var events: []
    property bool loaded: false
    readonly property string state: Lab.state === "ready" ? (loaded ? "ready" : "looking") : Lab.state

    function startOf(date) { return new Date(date.getFullYear(), date.getMonth(), date.getDate()) }
    /// The events of a day
    function of(date) {
        const from = root.startOf(date).getTime(), to = from + 86400000
        return root.events.filter(e => e.start.getTime() < to && Math.max(e.end.getTime(), e.start.getTime() + 1) > from)
    }
    /// What has not ended yet
    function after(now, count) { return root.events.filter(e => e.end.getTime() > now.getTime()).slice(0, count) }

    /// The first and the last month known, counted from this one
    property int least: 0
    property int most: 1
    /// Somebody looks at the month `n` from this one
    function reach(n) {
        if (n >= root.least && n <= root.most || Math.abs(n) > 24) return
        root.least = Math.min(root.least, n)
        root.most = Math.max(root.most, n)
        if (root.on && Lab.ready) root.load()
    }
    function load() {
        const now = new Date()
        const from = new Date(now.getFullYear(), now.getMonth() + root.least, 1), to = new Date(now.getFullYear(), now.getMonth() + root.most + 1, 1)
        Lab.call("calendar", { from: from.toISOString(), to: to.toISOString() }, r => {
            if (!r) return
            const next = r.map(e => {
                const start = new Date(e.starts_at), end = e.ends_at ? new Date(e.ends_at) : start
                return { key: e.key, title: e.title, start: start, end: end, all: !!e.all_day, tags: e.tags || [] }
            }).sort((a, b) => a.start - b.start)
            root.loaded = true
            if (JSON.stringify(next) !== JSON.stringify(root.events)) root.events = next
        })
    }
    Use { of: Lab; when: root.on }
    Timer { interval: 120000; running: root.on && Lab.ready; repeat: true; triggeredOnStart: true; onTriggered: root.load() }
}
