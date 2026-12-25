// The update of the distribution as the shell knows it: whether there is a newer version (the check
// of the session), how big it is, what runs now and what one can go back to, and the update itself.
// Everything that speaks of an update starts it here; its page in the Strix app (StrixAppUpdate)
// opens and shows how it goes. The password is asked in the shell's own window (Authenticate).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "StrixAppUpdateWords.js" as Words

Singleton {
    id: root

    /// The page of the update is wanted (StrixApp)
    signal wanted()

    readonly property alias job: work
    readonly property bool starting: work.starting
    /// The update runs or goes back; nothing else may start
    readonly property bool busy: work.busy

    /// What the check found: available, offline, checked, rev, added, changed, fixed, inside
    property var found: null
    readonly property bool available: !!root.found && !!root.found.available
    readonly property bool checking: check.running
    /// Neither the source nor its mirror answered, or the check itself did not work
    property bool failed: false
    function look() { if (!check.running) check.running = true }

    /// What runs: version, rev, made, running, before, newer, restart (strix-update standing)
    property var standing: null
    function stand() { if (!stands.running) stands.running = true }

    /// How much the update downloads: { download, unpacked, builds }, null while Nix works it out,
    /// false when it could not
    property var size: null
    property string sizeOf: ""
    /// Nix evaluates the whole system for it, so only the page asks, once per version
    function weigh() {
        if (!root.available || root.sizeOf === root.found.rev) return
        root.size = null
        root.sizeOf = root.found.rev
        weighs.running = false
        weighs.command = ["nice", "-n", "15", "strix-update", "size", root.sizeOf]
        weighs.running = true
    }

    /// What the last update brought (news.json)
    property var news: null

    /// The version that was asked for last, 0 for the newest
    property int going: 0
    function start() {
        root.wanted()
        root.going = 0
        work.start(["systemctl", "start", "--no-block", "strix-update.service"])
    }
    /// To an installed version by its number, back or forward
    function go(number) {
        root.going = number
        work.start(["systemctl", "start", "--no-block", "strix-generation@" + number + ".service"])
    }

    StrixAppUpdateJob {
        id: work
        name: "update"
        units: ["strix-update.service", "strix-update@*.service", "strix-link-update.service"]
        onOpened: root.wanted()
        onOver: state => {
            const words = Words.farewell(state, "")
            if (words) work.say(words.title, words.text, words.urgent)
            if (state.end.code === 0) root.look()
            root.stand()
        }
    }

    Process { id: check; command: ["strix-update", "check"]; onExited: code => root.failed = code !== 0 && code !== 5 }
    Process {
        id: stands
        command: ["strix-update", "standing"]
        stdout: StdioCollector { onStreamFinished: { try { root.standing = JSON.parse(text) } catch (e) { root.standing = ({}) } } }
    }
    Process {
        id: weighs
        stdout: StdioCollector { onStreamFinished: { try { root.size = JSON.parse(text) } catch (e) { root.size = false } } }
    }
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/update.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.found = JSON.parse(text()) } catch (e) {} }
        onLoadFailed: root.found = null
    }
    FileView {
        path: "/var/lib/strix/news.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.news = JSON.parse(text()) } catch (e) { root.news = null } }
    }
}
