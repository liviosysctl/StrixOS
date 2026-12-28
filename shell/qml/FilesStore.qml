// The way to the helper: ask({ do: "list", path }, answer => …, error => …). What it reports by itself comes as a signal.
import QtQuick
import Quickshell
import Quickshell.Io
import "FilesWords.js" as Words

Item {
    id: root

    property string home: Quickshell.env("HOME")
    property var folders: []
    property var drives: []
    property int trash: 0
    /// The files that lie ready to be pasted, of whatever program: { paths, cut }
    property var clip: null
    /// What takes a while, by its number: { verb, title, done, total }
    property var jobs: ({})
    signal changed(string pane, string path)
    signal measured(string pane, string path, real size)
    signal failed(string text)
    /// The helper runs anew: what is in sight has to be read again
    signal returned()

    property int last: 0
    property var waiting: ({})
    /// What was asked before the helper ran
    property var early: []
    property bool ready: false
    /// `otherwise` takes the error; without it the window says it
    function ask(what, then, otherwise) {
        const id = ++last
        waiting[id] = { then: then, otherwise: otherwise }
        const line = JSON.stringify(Object.assign({ id: id }, what)) + "\n"
        if (ready) helper.write(line); else early.push(line)
    }
    function look() { ask({ do: "places" }, got => { home = got.home; folders = got.folders; drives = got.drives; trash = got.trash }) }
    function hold(paths, cut) {
        clip = { paths: paths, cut: cut }
        ask({ do: "hold", urls: paths.map(Words.url), cut: cut })
    }
    /// Looks into the clipboard: another window or another program may have put something there, or taken it
    function peek(then) { ask({ do: "clip" }, got => { clip = got.paths ? got : null; then?.(got) }) }
    /// Starts a program that lives on by itself. What this window was opened for does not concern it: it may be another
    /// window like this one
    function start(command) {
        const without = {}
        for (const name of ["FILES_AT", "FILES_SHOW", "FILES_LOOK", "FILES_ASK", "FILES_HELPER", "FILES_EDITOR", "FILES_PHONE", "QS_APP_ID"]) without[name] = null
        Quickshell.execDetached({ command: command, environment: without })
    }
    /// The terminal, in a window that lives on its own
    readonly property var terminal: ["ghostty", "--quit-after-last-window-closed=true"]
    function open(path) { start(["xdg-open", Words.url(path)]) }

    /// The drive, the phone or the share something lies on, null for what lies on the system itself
    function drive(path) { return drives.filter(d => d.path !== "" && d.path !== "/" && Words.lies(path, d.path)).sort((a, b) => b.path.length - a.path.length)[0] ?? null }
    /// What the window calls a folder
    function called(path) { return path === home ? "Home" : path === "/" ? "This PC" : path === "trash:" ? "Trash" : drives.find(d => d.path === path)?.name ?? Words.nameOf(path) }

    /// Something that takes a while: it stands at the left with how far it is, and can be stopped there
    function work(verb, paths, what, then, otherwise) {
        const job = Date.now() + "-" + (++last)
        const put = now => { const all = Object.assign({}, jobs); if (now) all[job] = now; else delete all[job]; jobs = all }
        put({ verb: verb, title: paths.length === 1 ? called(paths[0]) : Words.things(paths.length), done: 0, total: 0 })
        // What was cut leaves the clipboard before it goes, so that nobody pastes it twice. Where nothing went it comes
        // back, unless something else was copied meanwhile
        const cut = what.do === "move" && clip?.cut && Words.among(clip.paths)[what.from[0]] ? clip.paths : null
        const stays = () => { if (cut) peek(got => { if (got.empty) hold(cut, true) }) }
        const begin = () => ask(Object.assign({ job: job }, what), got => { put(null); if (![got?.done, got?.made].some(all => all?.length > 0)) stays(); then(got); look() }, error => { put(null); stays(); if (otherwise) otherwise(error); else failed(error) })
        if (!cut) return begin()
        clip = null
        ask({ do: "let", paths: cut }, begin, begin)
    }
    function stop(job) { ask({ do: "stop", job: job }) }

    Process {
        id: helper
        running: true
        stdinEnabled: true
        onStarted: { root.ready = true; for (const line of root.early) write(line); root.early = []; if (root.ends > 0) root.returned() }
        onRunningChanged: if (!running) root.ended()
        command: [Quickshell.env("FILES_HELPER") ?? ""]
        stdout: SplitParser {
            onRead: line => {
                const got = JSON.parse(line)
                root.ends = 0
                if (got.ev === "changed") root.changed(got.pane, got.path)
                else if (got.ev === "size") root.measured(got.pane, got.path, got.size)
                else if (got.ev === "job") { if (root.jobs[got.job]) root.jobs = Object.assign({}, root.jobs, { [got.job]: Object.assign({}, root.jobs[got.job], { done: got.done, total: got.total }) }) }
                else {
                    const of = root.waiting[got.id]
                    delete root.waiting[got.id]
                    if (got.error !== undefined) { if (of?.otherwise) of.otherwise(got.error); else root.failed(got.error) }
                    else if (of?.then) of.then(got.ok)
                }
            }
        }
    }
    /// How often the helper has ended without a word in between. Nobody waits for an answer any more; it is started again,
    /// but not for ever
    property int ends: 0
    function ended() {
        ready = false
        const left = waiting
        waiting = {}; early = []; jobs = {}
        ends++
        for (const id in left) left[id].otherwise?.("Files cannot read folders at the moment")
        if (ends < 4) again.start(); else failed("What reads the folders does not start. Closing this window and opening it again may help")
    }
    Timer { id: again; interval: 400; onTriggered: helper.running = true }

    // Sticks, phones and the trash, for as long as somebody looks
    readonly property bool seen: Window.active
    onSeenChanged: if (seen) { look(); peek() }
    Component.onCompleted: look()
    Timer { interval: 5000; running: root.seen; repeat: true; onTriggered: root.look() }
}
