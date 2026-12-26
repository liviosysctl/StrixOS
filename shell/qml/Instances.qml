// The containers of the homelab as their Incus servers know them, and what can be done to them,
// through the program in STRIX_INSTANCES (packages/desk, instances.rs). The Strix app shows them
// beside the facts of a machine (StrixAppContainer): while one is `watched` they are asked for every
// few seconds, otherwise never. Without that program there are none.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string program: Quickshell.env("STRIX_INSTANCES") || ""
    readonly property bool there: program !== ""
    /// The machine that is open, or nothing
    property string watched: ""
    /// Every instance by its name, as `list` tells it, and with `share`: how much of one core it
    /// used since the last look, 0 to 100 and more, or null before the second look
    property var all: ({})
    /// Whether they were asked at all yet
    property bool asked: false
    /// What is being done right now, { what, name }, or null; and what went wrong with the last
    property var busy: null
    property string failed: ""

    function find(name) { return root.all[name] || null }

    onWatchedChanged: {
        root.failed = ""
        if (root.watched !== "") root.look()
    }
    function look() { if (root.there && !list.running) list.running = true }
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
            let error = "it could not be asked"
            try { const a = JSON.parse(answer.text); error = a.ok ? "" : a.error || error } catch (e) {}
            root.busy = null
            root.failed = error
            root.look()
        }
    }

    /// A terminal inside it, and its page in the interface of its server: windows of their own
    function shell(name) { if (root.there) Quickshell.execDetached([root.program, "shell", name]) }
    function web(name) { if (root.there) Quickshell.execDetached([root.program, "web", name]) }
}
