// One of the two jobs of the machine as the shell sees it: the version of the system (update) or
// the apps (store). The work is a service of the machine (packages/tools); this starts and stops
// it, reads how it stands from /run/strix/<name>.json and says once when it is over, also when the
// shell itself was started again in between.
import QtQuick
import Quickshell
import Quickshell.Io
import "StrixAppUpdateWords.js" as Words

Scope {
    id: root

    /// "update" or "store"
    required property string name
    /// The units that do it, for stopping
    required property var units
    /// Where the jobs tell: another folder in a test, never in a session
    readonly property string folder: Quickshell.env("STRIX_JOBS") || "/run/strix"
    readonly property string events: root.folder + "/" + root.name + ".events"

    /// How the last job stands (job.rs, State), null when none ran since the start
    property var state: null
    readonly property bool running: root.state !== null && !root.state.end
    /// The password is asked, and systemd waits for it
    readonly property bool asking: starter.running
    /// That, or the service has not said a word yet
    readonly property bool starting: starter.running || patience.running
    readonly property bool busy: root.running || root.starting
    /// Why it was not started, or ""
    property string problem: ""

    /// It ended just now
    signal over(var state)
    /// The notification about it was clicked
    signal opened()

    function start(command) {
        if (root.busy) return
        root.problem = ""
        starter.command = command
        starter.running = true
    }
    function stop() { Quickshell.execDetached(["systemctl", "stop", "--no-block"].concat(root.units)) }
    function say(title, text, urgent) {
        // The action waits until the notification is gone, so each has a process of its own
        teller.createObject(root, { command: ["notify-send", "--app-name=Strix", "--icon=strix" + (root.name === "update" ? "-update" : ""), "--urgency=" + (urgent ? "critical" : "normal"), "--action=default=Open", "--", title, text || ""] }).running = true
    }

    Component {
        id: teller
        Process {
            id: one
            stdout: StdioCollector { onStreamFinished: if (text.trim() === "default") root.opened() }
            onExited: one.destroy()
        }
    }

    Process {
        id: starter
        stderr: StdioCollector { id: said }
        onExited: code => {
            if (code === 0) { patience.restart(); return }
            // Cancelled is an answer, not a problem
            if (!/authenti|authori[sz]|denied|cancel/i.test(said.text)) root.problem = said.text.trim().split("\n")[0] || "It could not be started."
        }
    }
    Timer {
        id: patience
        interval: 20000
        onTriggered: root.problem = "It did not start."
    }

    /// The last run whose end was said, kept over a restart of the shell
    property string told: ""
    property bool recalled: false
    FileView {
        id: memory
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/told-" + root.name
        printErrors: false
        onLoaded: { root.told = text().trim(); root.recalled = true; root.look() }
        onLoadFailed: { root.recalled = true; root.look() }
    }
    function look() {
        const job = root.state
        if (!root.recalled || !job || !job.end || job.run === root.told) return
        root.told = job.run
        memory.setText(job.run + "\n")
        // One that ended long before this session is history
        if (Date.now() / 1000 - job.ended < 900) root.over(job)
    }

    FileView {
        path: root.folder + "/" + root.name + ".json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let next = null
            try { next = JSON.parse(text()) } catch (e) { return }
            if (!root.state || root.state.run !== next.run) patience.stop()
            root.state = next
            root.look()
        }
        onLoadFailed: root.state = null
    }
}
