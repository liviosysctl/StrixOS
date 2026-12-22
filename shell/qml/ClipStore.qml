// The clipboard history as data, for its panel (Clipboard): what was copied, newest first, and what
// is pinned before it, from strix-clipboard (packages/desk), which reads cliphist and keeps the pins.
// The list comes at once and without its pictures; a picture is unpacked when something shows it.
//   ClipStore { id: store }
//   store.load(); store.want(entry); store.read(entry)
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    /// { ref, pinned, kind: text | link | picture | colour, text }, a picture with file, size,
    /// format, width and height, a colour with colour ("#rrggbb")
    property var entries: []
    /// The list has been read once
    property bool loaded: false
    /// The files of the pictures that are there
    property var ready: ({})
    /// The whole text of what was asked for last: { ref, text, lines, characters, cut }
    property var whole: null

    visible: false

    function source(entry) { return entry && entry.file && root.ready[entry.file] ? "file://" + entry.file : "" }

    // ---------------------------------------------------------------- the list
    property bool again: false
    property var then: null
    /// Reads the list anew; `then` is called once it is there
    function load(then) {
        if (then) root.then = then
        if (list.running) root.again = true
        else list.running = true
    }
    Process {
        id: list
        command: ["strix-clipboard", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let entries = []
                try { entries = JSON.parse(text) } catch (e) { console.warn("Strix clipboard: the list cannot be read") }
                const ready = {}
                for (const e of entries) if (e.ready) ready[e.file] = true
                root.ready = ready
                root.asked = {}
                root.entries = entries
                root.loaded = true
                const then = root.then
                root.then = null
                if (then) then()
            }
        }
        onExited: if (root.again) { root.again = false; list.running = true }
    }

    // ---------------------------------------------------------------- the pictures
    /// Files that were asked for since the list was read, and those that wait for their turn
    property var asked: ({})
    property var waiting: []
    function want(entry) {
        if (!entry || !entry.file || root.ready[entry.file] || root.asked[entry.file]) return
        root.asked[entry.file] = true
        root.waiting.push(entry.file)
        Qt.callLater(root.unpack)
    }
    function unpack() {
        if (pictures.running || root.waiting.length === 0) return
        // The one asked for last is the one looked at
        pictures.files = root.waiting.reverse()
        root.waiting = []
        pictures.running = true
    }
    Process {
        id: pictures
        property var files: []
        command: ["strix-clipboard", "pictures"].concat(files.map(f => f.slice(f.lastIndexOf("/") + 1)))
        stdout: SplitParser {
            onRead: name => {
                const file = pictures.files.find(f => f.endsWith("/" + name))
                if (file) root.ready = Object.assign({}, root.ready, { [file]: true })
            }
        }
        onExited: Qt.callLater(root.unpack)
    }

    // ---------------------------------------------------------------- one text in full
    property string wanted: ""
    /// Asks for the whole text of an entry: it comes as `whole`
    function read(entry) {
        root.wanted = entry && entry.kind !== "picture" ? entry.ref : ""
        rest.restart()
    }
    // Walking through the list does not read every text on the way
    Timer {
        id: rest
        interval: 40
        onTriggered: if (!reading.running && root.wanted !== "" && !(root.whole && root.whole.ref === root.wanted)) {
            reading.ref = root.wanted
            reading.running = true
        }
    }
    Process {
        id: reading
        property string ref: ""
        command: ["strix-clipboard", "text", ref]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.whole = Object.assign(JSON.parse(text), { ref: reading.ref }) } catch (e) { root.whole = null }
            }
        }
        onExited: if (root.wanted !== reading.ref) rest.restart()
    }

    // ---------------------------------------------------------------- what is done with an entry
    /// Runs strix-clipboard with these words; `done` gets what it prints, or null when it failed
    function run(args, done) {
        const task = one.createObject(root, { command: ["strix-clipboard"].concat(args), done: done || null })
        task.running = true
    }
    Component {
        id: one
        Process {
            id: task
            property var done: null
            stdout: StdioCollector { id: said }
            onExited: code => {
                if (code !== 0) console.warn("Strix clipboard: " + task.command[1] + " failed")
                if (task.done) task.done(code === 0 ? said.text.trim() : null)
                task.destroy()
            }
        }
    }
}
