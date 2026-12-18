// Settings › Keys: tokens and SSH keys in one place, behind the password (strix-keys, packages/keys).
// Yours are in the keyring, which opens with the login; an app asks for a key by its name
// (strix-keys get NAME) and never keeps the value. The SSH keys are OpenSSH's files in ~/.ssh: the
// keyring keeps their passphrases and the agent gets them after the login. The machine's keys are
// root's: Unlock starts `strix-keys machine` through pkexec, which asks for the password, and the
// page speaks JSON lines with it. Leaving the page locks it and forgets every value it showed.
// A copied value goes to the clipboard marked sensitive, so the history and the phone leave it out.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property bool active: false
    onActiveChanged: if (!active) lock()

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
        calls.createObject(page, { command: command, input: input || "", done: done || null }).running = true
    }

    // The machine's side, started through pkexec: the password window of the shell asks first
    component Machine: Process {
        id: side
        command: ["/run/wrappers/bin/pkexec", "/run/current-system/sw/bin/strix-keys", "machine"]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => page.heard(side, line) }
        stderr: StdioCollector { id: said }
        onExited: code => page.ended(side, code, said.text.trim())
    }
    Component { id: machines; Machine {} }

    function unlock() {
        page.problem = ""
        page.unlocking = true
        page.session = machines.createObject(page)
        page.session.running = true
    }

    function heard(side, line) {
        if (side !== page.session) return
        let answer = {}
        try { answer = JSON.parse(line) } catch (e) { return }
        if (answer.ready) {
            page.unlocking = false
            page.unlocked = true
            page.machine = answer.keys || []
            if (answer.error) page.problem = answer.error
            refresh()
            return
        }
        const done = page.waiting.shift()
        if (done) done(answer)
    }

    function ended(side, code, said) {
        // The page locked it itself when it was left; anything else ended it under the page
        if (side === page.session) {
            page.session = null
            if (page.unlocking) {
                page.problem = code === 126 || code === 127 ? "Not unlocked: the password was not given."
                    : said !== "" ? said : "The keys of the machine did not open."
            } else {
                page.problem = said !== "" ? said : "The keys of the machine closed."
            }
            page.unlocking = false
            lock()
        }
        side.destroy()
    }

    /// A question to the machine's side; its answer goes to `done`
    function ask(request, done) {
        if (!page.session) return
        page.waiting = page.waiting.concat([done])
        page.session.write(JSON.stringify(request) + "\n")
    }

    function lock() {
        // Its stdin closing ends the machine's side; pkexec made it root, so it cannot be killed
        if (page.session) {
            page.session.stdinEnabled = false
            page.session = null
        }
        page.unlocked = false
        page.waiting = []
        page.shown = ({})
        page.form = null
        page.mine = []
        page.ssh = []
        page.machine = []
    }

    function refresh() {
        page.problem = ""
        run(["strix-keys", "list"], "", (code, out, err) => {
            if (code !== 0) { page.problem = err; return }
            try {
                const found = JSON.parse(out)
                page.mine = found.keys || []
                page.ssh = found.ssh || []
            } catch (e) { page.problem = "The keyring did not answer." }
        })
        ask({ op: "list" }, answer => { if (answer.keys) page.machine = answer.keys })
    }

    /// The value of a key, to `done`
    function value(drawer, name, done) {
        if (drawer === "machine") {
            ask({ op: "show", name: name }, answer => {
                if (answer.error) page.problem = answer.error
                else done(answer.value)
            })
        } else {
            run(["strix-keys", "get", name], "", (code, out, err) => {
                if (code === 0) done(out.replace(/\n$/, ""))
                else page.problem = err
            })
        }
    }

    function toggle(drawer, name) {
        const id = drawer + "/" + name
        if (page.shown[id] !== undefined) {
            const rest = Object.assign({}, page.shown)
            delete rest[id]
            page.shown = rest
            return
        }
        value(drawer, name, v => {
            const more = Object.assign({}, page.shown)
            more[id] = v
            page.shown = more
            hide.restart()
        })
    }
    Timer { id: hide; interval: 30000; onTriggered: page.shown = ({}) }

    function copy(drawer, name, entry) {
        value(drawer, name, v => run(["wl-copy", "--sensitive"], v, () => entry.copied()))
    }

    function save(drawer, name, secret, note, host) {
        page.saving = true
        page.formError = ""
        const done = problem => {
            page.saving = false
            if (problem) { page.formError = problem; return }
            page.form = null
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
        const done = problem => { if (problem) page.problem = problem; refresh() }
        if (drawer === "machine") ask({ op: "delete", name: name }, answer => done(answer.error || ""))
        else if (drawer === "ssh") run(["strix-keys", "ssh", "delete", name], "", (code, out, err) => done(code === 0 ? "" : err))
        else run(["strix-keys", "delete", name], "", (code, out, err) => done(code === 0 ? "" : err))
    }

    SettingGroup {
        title: "Keyring"
        Label {
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "caption"
            color: Theme.textMuted
            text: "Tokens and SSH keys in one place. Apps ask for a key by its name and never keep its value."
        }
        SettingRow {
            visible: !page.unlocked
            width: parent.width
            last: true
            title: "Locked"
            text: "Your password opens the keys. They lock again when you leave this page."
            Button {
                text: "Unlock"
                variant: "primary"
                loading: page.unlocking
                enabled: !page.unlocking
                onClicked: page.unlock()
            }
        }
    }

    // Only once there is something to show: a locked keyring has nothing behind it to list
    SettingGroup {
        title: "Keys"
        visible: page.unlocked || page.problem !== ""
        Label {
            visible: page.problem !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "caption"
            color: Theme.error
            text: page.problem
        }
        KeysDrawer {
            visible: page.unlocked
            width: parent.width
            keys: page
        }
    }
}
