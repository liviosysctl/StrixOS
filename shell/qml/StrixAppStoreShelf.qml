// The store as the shell knows it: what a search finds, what is known about one app, and the job
// that installs or removes one. `strix-store serve` holds the list of nixpkgs and answers, only
// while the page is open; installing is a service of the machine (packages/tools), so it goes on
// without any window.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "StrixAppUpdateWords.js" as Words

Singleton {
    id: root

    /// The page of an app is wanted, or that of the store with "" (StrixApp)
    signal wanted(string attr)

    readonly property alias job: work
    /// The page is looked at
    property bool open: false
    onOpenChanged: if (open) { rest.stop(); serve.running = true } else rest.restart()

    /// The list: { packages, at }, null when this computer has none yet
    property var list: null
    /// It answered since it was started
    property bool ready: false
    property bool fetching: false
    property string problem: ""

    /// What was asked for last and what it found; empty words find what is installed
    property string words: ""
    property string answered: ""
    property var hits: []
    function search(words) { root.words = words; root.ask({ search: words }) }

    /// By the name in nixpkgs: { app, size } or { problem }, as far as it is known
    property var known: ({})
    function about(attr) {
        if (root.known[attr] || attr === "") return
        root.know(attr, {})
        root.ask({ about: attr })
    }
    function know(attr, more) { root.known = Object.assign({}, root.known, { [attr]: Object.assign({}, root.known[attr], more) }) }
    /// Asked once more, after it could not be read
    function again(attr) {
        root.known = Object.assign({}, root.known, { [attr]: undefined })
        root.about(attr)
    }
    function fetch() {
        root.fetching = true
        root.problem = ""
        root.ask({ fetch: true })
    }

    function install(attr) { work.start(["strix-store", "install", attr, "--no-wait"]); root.last = attr }
    function remove(attr) { work.start(["strix-store", "remove", attr, "--no-wait"]); root.last = attr }
    /// The app the button was pressed for, until its job tells of itself
    property string last: ""
    /// The app a job is about, "" when none runs
    readonly property string at: work.running ? work.state.subject : work.starting ? root.last : ""

    /// Why nothing more can be installed or removed now, "" when it can
    readonly property string held: Updater.busy ? "Strix is updating." : work.busy ? "An app is being installed or removed." : ""

    /// The entry of an installed app among the programs, for its name, its icon and to open it
    function entry(app) {
        const id = String(app.name || "").toLowerCase()
        if (id === "") return null
        // Asked in a binding: it follows what gets installed
        const all = DesktopEntries.applications.values
        return all.find(e => e.id.toLowerCase() === id) || all.find(e => e.name.toLowerCase().replace(/ /g, "-") === id)
            || all.find(e => (e.command || []).some(c => c.split("/").pop() === id)) || null
    }
    function title(app) { const e = app.state ? root.entry(app) : null; return e ? e.name : app.name }

    // ------------------------------------------------------------------ The program behind it
    property var waiting: []
    function ask(what) {
        if (!serve.running || !root.ready) root.waiting = root.waiting.filter(w => !(w.search !== undefined && what.search !== undefined)).concat([what])
        else serve.write(JSON.stringify(what) + "\n")
    }
    Timer { id: rest; interval: 60000; onTriggered: serve.running = false }
    Process {
        id: serve
        command: ["strix-store", "serve"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                let told = null
                try { told = JSON.parse(line) } catch (e) { return }
                if (told.list !== undefined) {
                    root.list = told.list
                    root.fetching = false
                    root.ready = true
                    const asked = root.waiting
                    root.waiting = []
                    for (const what of asked) root.ask(what)
                    if (asked.length === 0) root.search(root.words)
                } else if (told.search !== undefined) {
                    if (told.search !== root.words) return
                    root.hits = told.hits
                    root.answered = told.search
                } else if (told.about !== undefined) {
                    const more = Object.assign({}, told)
                    delete more.about
                    root.know(told.about, more)
                } else if (told.problem !== undefined) {
                    root.fetching = false
                    root.problem = told.problem
                }
            }
        }
        onExited: {
            // It went away while someone looks: said, and asked anew by the button of the page
            if (root.open && !root.ready) root.problem = "The list of the apps cannot be read."
            root.ready = false
            root.fetching = false
        }
    }

    StrixAppUpdateJob {
        id: work
        name: "store"
        units: ["strix-store-install@*.service", "strix-store-remove@*.service"]
        onOpened: root.wanted(work.state ? work.state.subject : "")
        onOver: state => {
            const app = root.hits.find(h => h.attr === state.subject) || { name: state.subject.split(".").pop(), state: "installed" }
            const words = Words.farewell(state, root.title(app))
            if (words) work.say(words.title, words.text, words.urgent)
            // What is installed and what it takes is another answer now
            root.know(state.subject, { size: undefined })
            if (!serve.running) return
            root.search(root.words)
            root.ask({ about: state.subject })
        }
    }
}
