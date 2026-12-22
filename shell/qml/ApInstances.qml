// The containers of the homelab as their Incus servers know them, and what can be done to them,
// through the program in STRIX_INSTANCES (packages/desk, instances.rs). The panel of a machine
// (ApPanel) shows them: while one is `watched` they are asked for every few seconds, otherwise
// never. Without that program there are none, and a machine has no panel of its own.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string program: Quickshell.env("STRIX_INSTANCES") || ""
    readonly property bool there: program !== ""
    /// The machine whose panel is open, or nothing
    property string watched: ""
    /// Every instance by its name, as `list` tells it, and with `share`: how much of one core it
    /// used since the last look, 0 to 100 and more, or null before the second look
    property var all: ({})
    /// The servers that did not answer, and whether they were asked at all yet
    property var silent: []
    property bool asked: false
    /// What is being done right now, { what, name }, or null; and what went wrong with the last
    property var busy: null
    property string failed: ""
    /// Something is over: what, at which machine, and what went wrong or ""
    signal done(string what, string name, string error)

    function find(name) { return root.all[name] || null }

    onWatchedChanged: {
        root.failed = ""
        if (root.watched !== "") root.look()
    }
    function look() { if (root.there && !list.running) list.running = true }
    /// The pointer is on one of them: it may be opened next, and should not have to ask first
    function expect() { if (Date.now() - root.last > 8000) root.look() }
    Timer { interval: 3000; repeat: true; running: root.there && root.watched !== ""; onTriggered: root.look() }

    property real last: 0
    /// Takes what `list` printed
    function take(text) {
        let told = null
        try { told = JSON.parse(text) } catch (e) { return }
        const now = Date.now(), before = root.all, passed = (now - root.last) / 1000, out = {}
        for (const i of told.instances || []) {
            const b = before[i.name]
            // Nanoseconds of processor over the seconds since the last look; a machine that was
            // started anew counts from nothing again
            i.share = b && b.cpu !== null && i.cpu !== null && i.cpu >= b.cpu && passed > 0.5 && passed < 30 ? (i.cpu - b.cpu) / 1e7 / passed : null
            // Two looks right after one another say nothing: what the last one said still holds
            if (i.share === null && b && passed <= 0.5) i.share = b.share
            out[i.name] = i
        }
        root.last = now
        root.all = out
        root.silent = told.silent || []
        root.asked = true
    }
    Process {
        id: list
        command: [root.program, "list"]
        stdout: StdioCollector { onStreamFinished: root.take(text) }
    }

    /// Does something to a machine: start, stop, kill, restart, freeze, resume, snapshot, and
    /// restore or forget with the name of a snapshot. One thing at a time; false when it cannot
    function act(what, name, snapshot) {
        if (!root.there || root.busy !== null) return false
        root.failed = ""
        root.busy = { what: what, name: name }
        step.command = [root.program, what, name].concat(snapshot ? [snapshot] : [])
        step.running = true
        return true
    }
    Process {
        id: step
        stdout: StdioCollector { id: answer }
        onExited: {
            const was = root.busy
            let error = "it could not be asked"
            try { const a = JSON.parse(answer.text); error = a.ok ? "" : a.error || error } catch (e) {}
            root.busy = null
            root.failed = error
            root.look()
            if (was) root.done(was.what, was.name, error)
        }
    }

    /// A terminal inside it, and its page in the interface of its server: windows of their own
    function shell(name) { if (root.there) Quickshell.execDetached([root.program, "shell", name]) }
    function web(name) { if (root.there) Quickshell.execDetached([root.program, "web", name]) }

    /// The last lines of its journal, once they are there
    property string logged: ""
    property bool reading: false
    function log(name) {
        root.logged = ""
        root.reading = true
        journal.running = false
        journal.command = [root.program, "log", name]
        journal.running = true
    }
    Process {
        id: journal
        stdout: StdioCollector { onStreamFinished: { root.logged = text; root.reading = false } }
        onExited: code => { if (code !== 0) { root.reading = false; root.logged = "" } }
    }
}
