// What the chat knows: the staff, the talks, the projects, the commands, and the talks that are open.
// It asks strix-assistant and takes what that tells on its own (docs/talks.md of StrixApp, "The
// stream"). After a break of the link everything is read again, since nothing is told twice.
import QtQuick
import Quickshell
import qs
import "ChatLists.js" as Lists

Item {
    id: root

    /// The window is open; the lists are read when it first is
    property bool open: false
    property var link: line
    ChatLink { id: line }

    // ------------------------------------------------------------------ where it stands
    /// { signed_in, user, login } once the assistant answered
    property var status: null
    property var login: null
    /// The stream from the homelab stands
    property bool up: true
    /// The lists are read and kept fresh by the stream
    property bool fresh: false
    /// "away" (no assistant), "asking", "out" (signed out), "offline" (no homelab), "here"
    readonly property string place: !root.link.connected ? "away" : root.status === null ? "asking"
        : root.status.signed_in !== true ? "out" : !root.up ? "offline" : "here"
    /// One line over the field, for a while: something did not work, or it is done and lies somewhere
    property var note: null
    function complain(why) { root.note = { text: why, bad: true, path: "" }; hush.restart() }
    function tell(text, path) { root.note = { text: text, bad: false, path: path || "" }; hush.restart() }
    Timer { id: hush; interval: 8000; onTriggered: root.note = null }

    property var staff: []
    property var talks: []
    property var projects: []
    property var commands: []
    /// The computers of the staff: { open, waiting } (docs/workplace.md), or null
    property var workplace: null
    /// What Livio deleted, until it can no longer be brought back
    property var leaving: ({})
    readonly property var shownTalks: Lists.nested(root.talks.filter(t => !root.leaving[t.id]))

    onOpenChanged: if (root.open) root.start()
    function start() {
        if (!root.link.connected) return
        root.link.ask("status", {}, s => {
            root.status = s
            if (s.link !== undefined) root.up = s.link
            root.login = s.signed_in ? null : s.login || root.login
            if (s.signed_in && !root.fresh) root.reload()
        }, root.complain)
    }
    /// Does it as soon as the lists are there
    property var waiting: []
    function once(done) { if (root.fresh) done(); else root.waiting.push(done) }
    /// One of the lists that the service gives whole: talks, projects, commands (these by their word)
    function read(list) {
        root.link.ask(list, {}, r => root[list] = list === "commands" ? (r || []).sort((a, b) => a.name.localeCompare(b.name)) : r || [], root.complain)
    }
    function reload() {
        root.link.ask("staff", {}, r => {
            root.staff = r || []
            root.fresh = true
            const waiting = root.waiting
            root.waiting = []
            for (const done of waiting) done()
        }, root.complain)
        for (const list of ["talks", "projects", "commands"]) root.read(list)
        root.link.ask("workplace", {}, r => root.workplace = r || null)
        for (const id in root.sessions) if (root.sessions[id].loaded || root.sessions[id].trouble !== "") root.sessions[id].load()
    }
    Connections {
        target: root.link
        function onConnectedChanged() {
            if (!root.link.connected) { root.fresh = false; return }
            if (root.open) root.start()
        }
        function onEvent(name, data) { root.hear(name, data) }
    }

    /// The homelab did not answer and one does not want to wait: any answer brings the stream back at once
    property bool trying: false
    function look() {
        root.trying = true
        root.link.ask("staff", {}, () => root.trying = false, () => root.trying = false)
    }
    function signIn() {
        root.link.ask("login", {}, r => {
            if (r && r.code) {
                root.login = r
                Quickshell.execDetached(["xdg-open", r.url_complete || r.url])
            } else root.start()
        }, root.complain)
    }
    // The sign-in finishes in the browser; the window looks until it has
    Timer { interval: 3000; repeat: true; running: root.open && root.login !== null && root.place === "out"; onTriggered: root.start() }
    /// The service is not running: starts it, the line comes back by itself
    function wake() { Quickshell.execDetached(["systemctl", "--user", "start", "strix-assistant.service"]) }

    // ------------------------------------------------------------------ what is told
    function hear(name, data) {
        if (name === "link") {
            const back = data.up === true && !root.up
            root.up = data.up === true
            if (back) { root.fresh = false; if (root.open) root.start() }
        } else if (name === "talk") {
            root.talks = data.archived ? Lists.without(root.talks, data.id) : Lists.put(root.talks, data)
            if (root.sessions[data.id]) root.sessions[data.id].meet(data)
        } else if (name === "message") {
            if (root.sessions[data.talk]) root.sessions[data.talk].put(data)
        } else if (name === "delta") {
            if (root.sessions[data.talk]) root.sessions[data.talk].more(data.message, data.text)
        } else if (name === "staff") {
            if (root.staff.length > 0) root.staff = Lists.put(root.staff, data)
        } else if (name === "gone") {
            if (data.message) { if (root.sessions[data.talk]) root.sessions[data.talk].gone(data.message) }
            else { root.talks = Lists.without(root.talks, data.talk); root.lost(data.talk) }
        } else if (name === "workplace") root.workplace = data
    }
    /// A talk is gone for good
    signal lost(string id)

    function one(id) { return root.staff.find(s => s.id === id) || { id: id, name: id, job: "", state: "idle", waiting: 0, cost: 0 } }
    function name(id) { return root.one(id).name }

    // ------------------------------------------------------------------ the talks that are open
    /// A talk is opened for the first time since the shell runs
    signal opened(var session)
    /// By id. What is typed in them stays when one goes from one to the other
    property var sessions: ({})
    Component { id: maker; ChatSession { store: root } }
    /// `begun` has who, project, secret, origin: a talk that does not exist yet
    function fresher(begun) { return maker.createObject(root, Object.assign({ loaded: true }, begun)) }
    function session(id) {
        let s = root.sessions[id]
        if (!s) {
            s = maker.createObject(root, { talk: id })
            const known = root.talks.find(t => t.id === id)
            if (known) s.meet(known)
            root.sessions[id] = s
            root.opened(s)
        }
        if (!s.loaded) s.load()
        return s
    }
    /// A talk is let go of: it is read again when one comes back to it
    signal closed(var session)
    /// The talks one was in last are kept, so that going back is at once; the ones before them are let go,
    /// unless something waits in them to be sent or one of the staff works there
    property var order: []
    readonly property int most: 10
    function tidy(shown) {
        const used = shown.filter(s => s && s.talk !== "").map(s => s.talk)
        root.order = used.concat(root.order.filter(id => used.indexOf(id) < 0))
        for (const id of Object.keys(root.sessions)) {
            const at = root.order.indexOf(id)
            if ((at < 0 || at >= root.most) && used.indexOf(id) < 0 && root.sessions[id].idle) root.release(id)
        }
    }
    function release(id) {
        const s = root.sessions[id]
        if (!s) return
        delete root.sessions[id]
        root.order = root.order.filter(o => o !== id)
        root.closed(s)
        s.destroy()
    }
    /// The first message goes out: the talk is made for it
    function begin(session, done, refused) {
        const ask = { who: session.who, model: session.model }
        if (session.project !== "") ask.project = session.project
        if (session.secret) ask.private = true
        if (session.origin) ask.parent = session.origin
        root.link.ask("talk_new", ask, talk => {
            session.meet(talk)
            root.sessions[talk.id] = session
            root.talks = Lists.put(root.talks, talk)
            done()
        }, refused)
    }

    // ------------------------------------------------------------------ what is done with a talk
    function change(id, patch) {
        const was = root.talks.find(t => t.id === id)
        if (was) root.talks = patch.archived ? Lists.without(root.talks, id) : Lists.put(root.talks, Object.assign({ id: id }, patch))
        if (root.sessions[id]) root.sessions[id].meet(Object.assign({}, was || { id: id, who: root.sessions[id].who }, patch))
        root.link.ask("talk_change", Object.assign({ id: id }, patch), null, why => {
            if (was) root.talks = Lists.put(root.talks, was)
            root.complain(why)
        })
    }
    /// Out of the list at once; really gone when `drop` is called, back with `keep`
    function leave(id) { root.leaving = Object.assign({}, root.leaving, { [id]: true }) }
    function keep(id) { const l = Object.assign({}, root.leaving); delete l[id]; root.leaving = l }
    function drop(id) {
        root.link.ask("talk_drop", { id: id }, () => { root.talks = Lists.without(root.talks, id); root.keep(id) }, why => { root.keep(id); root.complain(why) })
    }
}
