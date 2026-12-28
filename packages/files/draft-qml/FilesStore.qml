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
    /// What lies ready to be pasted: { paths, cut }
    property var clip: null
    /// What takes a while, by its number: { verb, title, done, total }
    property var jobs: ({})
    signal changed(string pane, string path)
    signal measured(string pane, string path, real size)
    signal failed(string text)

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
        // Other programs get them too
        Quickshell.execDetached(["wl-copy", "--type", "text/uri-list", paths.map(Words.url).join("\r\n")])
    }
    function open(path) { Quickshell.execDetached(["xdg-open", path]) }

    /// Something that takes a while: it stands at the left with how far it is, and can be stopped there
    function work(verb, paths, what, then, otherwise) {
        const job = Date.now() + "-" + (++last)
        const put = now => { const all = Object.assign({}, jobs); if (now) all[job] = now; else delete all[job]; jobs = all }
        put({ verb: verb, title: paths.length === 1 ? Words.nameOf(paths[0]) : Words.things(paths.length), done: 0, total: 0 })
        ask(Object.assign({ job: job }, what), got => { put(null); then(got); look() }, error => { put(null); if (otherwise) otherwise(error); else failed(error) })
    }
    function stop(job) { ask({ do: "stop", job: job }) }

    Process {
        id: helper
        running: true
        stdinEnabled: true
        onStarted: { root.ready = true; for (const line of root.early) write(line); root.early = [] }
        command: [Quickshell.env("FILES_HELPER") || Quickshell.shellDir + "/../helper.sh"]
        stdout: SplitParser {
            onRead: line => {
                const got = JSON.parse(line)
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
    Component.onCompleted: look()
    Timer { interval: 5000; running: true; repeat: true; onTriggered: root.look() }
}
