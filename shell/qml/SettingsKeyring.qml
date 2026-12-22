// The keys behind Settings › Keys (strix-keys, packages/keys), as KeysDrawer shows them.
// Yours are in the keyring, which opens with the login; an app asks for a key by its name
// (strix-keys get NAME) and never keeps the value. The SSH keys are OpenSSH's files in ~/.ssh: the
// keyring keeps their passphrases and the agent gets them after the login. The machine's keys are
// root's: unlock() starts `strix-keys machine` through pkexec, which asks for the password, and
// this speaks JSON lines with it. lock() ends it and forgets every value that was shown.
// A copied value goes to the clipboard marked sensitive, so the history and the phone leave it out.
import QtQuick
import Quickshell.Io

Item {
    id: ring

    visible: false

    property bool unlocked: false
    property bool unlocking: false
    property string problem: ""
    /// Yours: [{name, note, changed}]; the SSH keys: [{name, public, encrypted, kept}]
    property var mine: []
    property var ssh: []
    /// The machine's: [{name, note, nix, changed, uses}]
    property var machine: []
    /// "yours/NAME" or "machine/NAME" to the value shown
    property var shown: ({})
    /// The open form: {drawer, name, note, host}, name empty for a new key
    property var form: null
    property string formError: ""
    property bool saving: false

    /// The machine's side while the page is open, and the answers it still owes
    property var session: null
    property var waiting: []

    // A command of the person, its input on stdin (never as an argument), its output to `done`
    component Call: Process {
        id: call
        property string input: ""
        property var done: null
        stdinEnabled: input !== ""
        stdout: StdioCollector { id: out }
        stderr: StdioCollector { id: err }
        onStarted: if (input !== "") { write(input); stdinEnabled = false }
        onExited: code => Qt.callLater(() => {
            if (call.done) call.done(code, out.text, err.text.trim())
            call.destroy()
        })
    }
    Component { id: calls; Call {} }

    function run(command, input, done) {
        calls.createObject(ring, { command: command, input: input || "", done: done || null }).running = true
    }

    // The machine's side, started through pkexec: the password window of the shell asks first
    component Machine: Process {
        id: side
        command: ["/run/wrappers/bin/pkexec", "/run/current-system/sw/bin/strix-keys", "machine"]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => ring.heard(side, line) }
        stderr: StdioCollector { id: said }
        onExited: code => ring.ended(side, code, said.text.trim())
    }
    Component { id: machines; Machine {} }

    function unlock() {
        ring.problem = ""
        ring.unlocking = true
        ring.session = machines.createObject(ring)
        ring.session.running = true
    }

    function heard(side, line) {
        if (side !== ring.session) return
        let answer = {}
        try { answer = JSON.parse(line) } catch (e) { return }
        if (answer.ready) {
            ring.unlocking = false
            ring.unlocked = true
            ring.machine = answer.keys || []
            ring.problem = answer.error || ""
            refresh()
            return
        }
        const done = ring.waiting.shift()
        if (done) done(answer)
    }

    function ended(side, code, said) {
        // The ring locked it itself when it was left; anything else ended it under the page
        if (side === ring.session) {
            ring.session = null
            if (ring.unlocking) {
                ring.problem = code === 126 || code === 127 ? "Not unlocked: the password was not given."
                    : said !== "" ? said : "The keys of the machine did not open."
            } else {
                ring.problem = said !== "" ? said : "The keys of the machine closed."
            }
            ring.unlocking = false
            lock()
        }
        side.destroy()
    }

    /// A question to the machine's side; its answer goes to `done`
    function ask(request, done) {
        if (!ring.session) return
        ring.waiting = ring.waiting.concat([done])
        ring.session.write(JSON.stringify(request) + "\n")
    }

    function lock() {
        // Its stdin closing ends the machine's side; pkexec made it root, so it cannot be killed
        if (ring.session) {
            ring.session.stdinEnabled = false
            ring.session = null
        }
        ring.unlocked = false
        ring.unlocking = false
        ring.waiting = []
        ring.shown = ({})
        ring.form = null
        ring.mine = []
        ring.ssh = []
        ring.machine = []
    }

    /// Reads the lists again. What went wrong before stays said until the next thing is done
    function refresh() {
        run(["strix-keys", "list"], "", (code, out, err) => {
            if (code !== 0) { ring.problem = err; return }
            try {
                const found = JSON.parse(out)
                ring.mine = found.keys || []
                ring.ssh = found.ssh || []
            } catch (e) { ring.problem = "The keyring did not answer." }
        })
        ask({ op: "list" }, answer => { if (answer.keys) ring.machine = answer.keys })
    }

    /// The value of a key, to `done`
    function value(drawer, name, done) {
        ring.problem = ""
        if (drawer === "machine") {
            ask({ op: "show", name: name }, answer => {
                if (answer.error) ring.problem = answer.error
                else done(answer.value)
            })
        } else {
            run(["strix-keys", "get", name], "", (code, out, err) => {
                if (code === 0) done(out.replace(/\n$/, ""))
                else ring.problem = err
            })
        }
    }

    function toggle(drawer, name) {
        const id = drawer + "/" + name
        if (ring.shown[id] !== undefined) {
            const rest = Object.assign({}, ring.shown)
            delete rest[id]
            ring.shown = rest
            return
        }
        value(drawer, name, v => {
            const more = Object.assign({}, ring.shown)
            more[id] = v
            ring.shown = more
            hide.restart()
        })
    }
    Timer { id: hide; interval: 30000; onTriggered: ring.shown = ({}) }

    function copy(drawer, name, entry) {
        value(drawer, name, v => run(["wl-copy", "--sensitive"], v, () => entry.copied()))
    }

    function save(drawer, name, secret, note, host) {
        ring.saving = true
        ring.formError = ""
        ring.problem = ""
        const done = problem => {
            ring.saving = false
            if (problem) { ring.formError = problem; return }
            ring.form = null
            refresh()
        }
        if (drawer === "machine") {
            ask({ op: "set", name: name, value: secret, note: note, nix: host }, answer => done(answer.error || ""))
        } else {
            run(note === "" ? ["strix-keys", "set", name] : ["strix-keys", "set", name, note], secret,
                (code, out, err) => done(code === 0 ? "" : err))
        }
    }

    function remove(drawer, name) {
        ring.problem = ""
        const done = problem => { if (problem) ring.problem = problem; refresh() }
        if (drawer === "machine") ask({ op: "delete", name: name }, answer => done(answer.error || ""))
        else if (drawer === "ssh") run(["strix-keys", "ssh", "delete", name], "", (code, out, err) => done(code === 0 ? "" : err))
        else run(["strix-keys", "delete", name], "", (code, out, err) => done(code === 0 ? "" : err))
    }

}
