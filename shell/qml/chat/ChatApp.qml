// Where one is in the chat and what one does there: which talk or project is open, what stands beside
// it, and every deed the keys, the menus and the buttons share. The views read it and call it.
import QtQuick
import Quickshell
import Quickshell.Io
import ".."

Item {
    id: root

    property bool shown: false
    signal closing()
    readonly property ChatStore store: ChatStore { open: root.shown }
    readonly property ChatDrafts drafts: ChatDrafts { store: root.store }
    Connections {
        target: root.store
        function onOpened(session) { root.drafts.fill(session, session.talk) }
        function onClosed(session) {
            root.drafts.leave(session)
            for (const key in root.begun) if (root.begun[key] === session) delete root.begun[key]
        }
        function onLost(id) {
            if (root.besideKind === "side" && root.beside.session.talk === id) root.beside = null
            if (root.session && root.session.talk === id) root.arriveAnew()
            // After the views have turned to something else
            Qt.callLater(root.store.release, id)
        }
    }
    onSessionChanged: Qt.callLater(root.tidy)
    onBesideChanged: { if (root.beside) root.aired = false; Qt.callLater(root.tidy) }
    /// The computer that was watched is gone
    readonly property bool blind: root.besideKind === "screen" && root.works(root.session) === null
    onBlindChanged: if (root.blind) Qt.callLater(() => { if (root.blind) root.beside = null })
    function tidy() { root.store.tidy([root.session, root.besideKind === "side" ? root.beside.session : null]) }
    /// ChatWindow while there is one
    property var window: null

    /// "talk" (also one that has not begun), "project" or "newproject"
    property string view: "talk"
    property var session: null
    property string project: ""
    /// What stands at the right: { kind: "file", id, name } or { kind: "file", project, name },
    /// { kind: "files" }, { kind: "one", who, part }, { kind: "commands" }, { kind: "side", session },
    /// { kind: "screen" }; or null
    property var beside: null
    readonly property string besideKind: root.beside ? root.beside.kind : ""
    readonly property int besideFile: root.besideKind === "file" ? root.beside.id || 0 : 0
    /// The window has no room for the list at the left; it comes over the talk while it is wanted
    property bool narrow: false
    property bool aired: false

    // ------------------------------------------------------------------ going
    /// The window was opened
    function arrive() { if (!root.session) root.begin(["glados"]); else Qt.callLater(root.toField) }
    function go(view) { root.view = view; root.beside = null; root.choosing = false; root.aired = false }
    function open(id) {
        const talk = root.store.talks.find(t => t.id === id)
        // A question on the side opens beside the talk it was asked in
        if (talk && talk.parent && root.store.talks.some(t => t.id === talk.parent.talk)) {
            root.go("talk")
            root.session = root.store.session(talk.parent.talk)
            root.beside = { kind: "side", session: root.store.session(id) }
            return
        }
        root.go("talk")
        root.session = root.store.session(id)
        Qt.callLater(root.toField)
    }
    function isOpen(id) { return root.view === "talk" && root.session !== null && (root.session.talk === id && !(root.besideKind === "side") || root.besideKind === "side" && root.beside.session.talk === id) }

    /// The talks that have not begun, by whom and where: what was typed in them stays
    property var begun: ({})
    function unborn(key, start) {
        const was = root.begun[key]
        if (was && was.talk === "" && was.turns.count === 0) return was
        return root.begun[key] = root.drafts.fill(root.store.fresher(start), "new:" + key)
    }
    function begin(who, secret) {
        root.go("talk")
        root.session = root.unborn(who.join(",") + (secret ? ":private" : ""), { who: who, secret: secret === true })
        Qt.callLater(root.toField)
    }
    /// A new talk with those one is with
    function fresh(secret) { root.begin(root.session && !root.session.several ? root.session.who : ["glados"], secret) }
    /// Between a private talk and one that is remembered, before it has begun
    function keepSecret(on) { const typed = root.session.typed; root.session.typed = ""; root.begin(root.session.who, on); if (root.session.typed === "") root.session.typed = typed }
    /// The face of one of them: where it waits, else a talk with it
    function face(id) {
        if (root.choosing) { root.chose(id); return }
        const waits = root.store.one(id).waiting > 0 ? root.store.talks.find(t => t.state === "waiting" && t.who.indexOf(id) >= 0) : null
        if (waits) root.open(waits.id)
        else root.begin([id])
    }
    /// A talk with several: the faces at the left are then switched on and off
    property bool choosing: false
    function several() {
        if (root.choosing) { root.chosen(); return }
        root.begin(root.session && root.session.several && root.session.talk === "" ? root.session.who : [])
        root.choosing = true
        root.aired = root.narrow
    }
    function chosen() { root.choosing = false; root.aired = false; root.toField() }
    function chose(id) {
        const who = root.session.who.indexOf(id) >= 0 ? root.session.who.filter(w => w !== id) : root.session.who.concat([id])
        const typed = root.session.typed
        root.session.typed = ""
        root.session = root.unborn(who.join(","), { who: who })
        root.session.typed = typed
    }

    function openProject(id) {
        root.go("project")
        root.project = id
        root.session = root.unborn("project:" + id, { who: ["glados"], project: id })
        Qt.callLater(root.toField)
    }
    function newProject() { root.go("newproject") }
    /// About a message of the staff: its talk, else a new one that begins with its words
    function about(id) {
        root.store.once(() => root.store.link.ask("messages", { limit: 80 }, list => {
            const m = (list || []).find(e => String(e.id) === String(id))
            if (!m) { root.store.complain("This message is not there any more."); return }
            root.store.link.ask("ack", { id: m.id })
            // What a job found is a talk of its own
            const at = /^talk:(.+)$/.exec(m.subject || "")
            if (at || m.talk) { root.open(at ? at[1] : m.talk); return }
            root.begin([m.channel])
            if (root.session.remarks.count === 0) root.session.mark({ quote: m.text })
        }, root.store.complain))
    }

    // ------------------------------------------------------------------ beside the talk
    function show(file) { root.beside = Object.assign({ kind: "file" }, file) }
    /// Opens it, or closes it when it is what is open
    function toggle(what) { root.beside = root.besideKind === what.kind && root.beside.part === what.part && root.beside.who === what.who ? null : what }
    /// A question on the side about an answer
    function aside(session, number) {
        root.beside = { kind: "side", session: root.unborn("side:" + session.talk + ":" + number, { who: session.who.slice(0, 1), secret: session.secret, project: session.project, origin: { talk: session.talk, message: number } }) }
    }
    /// The computer at which one works for this talk, or null. Atlas at a piece of code has no talk:
    /// it is seen from the talks with him alone
    function works(session) {
        const p = root.store.workplace
        if (!p || !session) return null
        return (p.open || []).concat(p.waiting || []).find(w => w.talk ? w.talk === session.talk : session.who.length === 1 && session.who[0] === w.who) || null
    }
    /// One step back: what is beside, the choice of several, the list over the talk, the window
    function back() {
        if (root.choosing) root.chosen()
        else if (root.aired) { root.aired = false; root.toField() }
        else if (root.beside) { root.beside = null; root.toField() }
        else if (root.view === "newproject") root.arriveAnew()
        else root.closing()
    }
    function arriveAnew() { root.session = null; root.arrive(); root.view = "talk" }

    // ------------------------------------------------------------------ deeds
    function toField() { if (root.window) root.window.toField() }
    function follow(link) {
        if (/^(https?|mailto):/.test(link)) Quickshell.execDetached(["xdg-open", link])
        else if (/^(item|doc):/.test(link)) Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "app"].concat(link.startsWith("item:") ? ["thing", link.slice(5)] : ["read", link.slice(4).split("/").slice(0, 2).join("/"), link.slice(4).split("/").slice(2).join("/")]))
    }
    /// What files go into: the talk that is typed in
    readonly property var target: root.besideKind === "side" ? root.beside.session : root.session
    function choose() { if (root.window) root.window.choose("") }
    /// Files go with the message, or into a project when one is named
    function chooseFor(project) { if (root.window) root.window.choose(project) }
    function add(paths, project) {
        for (const p of paths) {
            const url = String(p), name = decodeURIComponent(url.split("/").pop())
            if (!project) root.target.attach("file_send", { path: url }, name)
            else root.store.link.ask("file_send", { path: url }, f => root.store.link.ask("file_keep", { id: f.id, project: project }, () => root.added(project), root.store.complain), root.store.complain)
        }
    }
    /// A file came into a project
    signal added(string project)
    function windowPicture() { root.target.attach("window_send", {}, "The window behind") }

    property bool listening: false
    function dictate() {
        const to = root.target
        if (root.listening) {
            root.listening = false
            root.store.link.ask("dictate_stop", {}, r => { const words = String(r && r.text || "").trim(); if (words !== "") to.typed = to.typed + (to.typed === "" || /\s$/.test(to.typed) ? "" : " ") + words; else root.store.complain("Nothing was heard.") }, root.store.complain)
        } else root.store.link.ask("dictate_start", {}, () => root.listening = true, root.store.complain)
    }
    onShownChanged: if (!root.shown && root.listening) root.dictate()

    function setModel(session, model) {
        session.model = model
        if (session.talk !== "") root.store.change(session.talk, { model: model })
    }
    function menu(id, item, x, y) { const t = root.store.talks.find(e => e.id === id) || (root.session.talk === id ? { id: id, title: root.session.title, who: root.session.who, pinned: root.session.pinned, archived: root.session.archived } : null); if (t) root.menuOf(t, item, x, y) }
    function menuOf(talk, item, x, y) { if (root.window) root.window.menu.of(talk, item, x, y) }
    function rename(id) { if (!root.isOpen(id)) root.open(id); Qt.callLater(() => { if (root.window) root.window.rename() }) }
    function archive(talk) {
        root.store.change(talk.id, { archived: !talk.archived })
        root.store.tell(talk.archived ? "Out of the archive." : "In the archive, at the end of the list.")
        if (!talk.archived && root.isOpen(talk.id)) root.arriveAnew()
    }
    function remove(talk) {
        if (root.isOpen(talk.id)) root.arriveAnew()
        if (root.window) root.window.side.away(talk)
    }
    function exported(id) { root.store.link.ask("talk_export", { id: id }, r => root.store.tell("The chat is in the downloads.", r.path), root.store.complain) }
}
