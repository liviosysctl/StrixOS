// The Strix app on the PC: one window for the things of Livio's days, of the homelab and of this
// computer, after the plan of the app. At the left its parts: Today, the to-dos, the calendar, the
// tickets and incidents, the notes, the docs and the homelab, and then the store and the update of
// the system itself, which need neither the homelab nor a sign-in; over all of them the search
// (Ctrl K). Talks with the staff stand in a window of their own (chat/). Every thing has a key
// (TODO-12, NOTE-5) and opens beside the part one is in, with what it points to and
// what points to it (StrixAppItem); a key in a text leads to it, a link in the docs to its page.
// What it knows comes from StrixAppData; the look is StrixUI's, in the theme of the session.
//
// Opened by strix-app [PART] (ipc: app open), from Search as "Strix" among the apps. The window is
// made when it is first opened and let go a while after it was closed.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Strix
import Strix.Shell
import "StrixAppMarkdown.js" as Markdown

Scope {
    id: root

    property bool open: false
    property bool used: false
    readonly property alias store: store

    readonly property var parts: [
        { id: "today", title: "Today", icon: "sun", wide: 1480 },
        { id: "todos", title: "To-dos", icon: "check", wide: 960 },
        { id: "calendar", title: "Calendar", icon: "calendar", wide: 2000 },
        { id: "tickets", title: "Tickets", icon: "ticket", wide: 1600 },
        { id: "notes", title: "Notes", icon: "file-text", wide: 1480 },
        { id: "docs", title: "Docs", icon: "book-open", wide: 1560 },
        { id: "homelab", title: "Homelab", icon: "server", wide: 1400 },
        // Of this computer: they work without the homelab
        { id: "store", title: "Store", icon: "package", wide: 880, here: true },
        { id: "update", title: "Update", icon: "refresh-cw", wide: 880, here: true }
    ]
    property string part: "today"
    /// The view inside a part that has several: the homelab's machines, git, staff; an app of the store
    property string view: ""
    /// The thing that is open beside the part, by its key
    property string item: ""
    /// The page of the docs: { repo, path, anchor }
    property var doc: null
    /// What was looked at before, newest last, for the way back
    property var past: []
    readonly property bool canBack: root.past.length > 0

    function place() { return { part: root.part, view: root.view, item: root.item, doc: root.doc } }
    function leave() { root.past = root.past.concat([root.place()]).slice(-40) }
    function go(part, view) {
        if (!root.parts.some(p => p.id === part)) return
        if (part !== root.part || (view || "") !== root.view || root.item !== "") root.leave()
        root.part = part
        root.view = view || ""
        root.item = ""
        root.keep()
    }
    function back() {
        if (!root.canBack) return
        const was = root.past[root.past.length - 1]
        root.past = root.past.slice(0, -1)
        root.part = was.part
        root.view = was.view
        root.doc = was.doc
        root.item = was.item
    }
    /// Opens a thing beside the part one is in
    function show(key) {
        if (key === root.item) return
        root.leave()
        root.item = key
    }
    /// Goes to the part a thing belongs to, and opens it there
    function find(key) {
        const kind = store.kindOf(key)
        root.leave()
        root.part = ({ todo: "todos", note: "notes", event: "calendar", ticket: "tickets", incident: "tickets", asset: "homelab" })[kind] || root.part
        root.view = kind === "incident" ? "incidents" : ""
        root.item = key
        root.keep()
    }
    function read(repo, path, anchor) {
        root.leave()
        root.doc = { repo: repo, path: path, anchor: anchor || "" }
        root.part = "docs"
        root.view = ""
        root.item = ""
        root.recent = [{ repo: repo, path: path }].concat(root.recent.filter(r => r.repo !== repo || r.path !== path)).slice(0, 8)
        root.keep()
    }
    /// A link in a text: to a thing, to a page, or out into the browser
    function follow(link) {
        const thing = String(link).match(/^item:(.+)$/), forge = Markdown.onForge(link), page = Markdown.page(link) || forge
        const source = page ? store.docs.find(s => s.repo === page.repo) : null
        if (thing) root.show(thing[1])
        else if (page && source && (!forge || forge.branch === source.branch)) {
            const at = Markdown.place(source.pages || [], page.path)
            if (at !== "") root.read(page.repo, at, at === page.path ? page.anchor : "")
            // A folder of pictures, or a page that is gone: Forgejo shows what there is
            else Quickshell.execDetached(["xdg-open", "https://git.strix-lab.ch/" + page.repo + "/src/branch/" + source.branch + "/" + encodeURI(page.path.replace(/readme\.md$/i, ""))])
        } else if (page && !forge) root.read(page.repo, page.path, page.anchor)
        else if (/^(https?|mailto):/.test(link)) Quickshell.execDetached(["xdg-open", link])
    }
    signal searchWanted()

    // Talks with the staff stand in the chat (chat/Chat): one begun in the field of Super A goes on
    // there, and a message of theirs is answered there
    function chat(call, id) { Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "chat", call, String(id)]) }
    function resume(id) { root.chat("talk", id) }
    function answer(message) { root.chat("message", message.id) }

    Connections { target: Updater; function onWanted() { root.start("update") } }
    Connections { target: StrixAppStoreShelf; function onWanted(attr) { root.start("store"); if (attr !== "") root.go("store", attr) } }

    // Where one was, for the next time: the part, the page, the pages read last
    property var recent: []
    FileView {
        id: kept
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/app.json"
        printErrors: false
        blockLoading: true
    }
    function keep() { kept.setText(JSON.stringify({ part: root.part, doc: root.doc, recent: root.recent })) }
    function recall() {
        try {
            const was = JSON.parse(kept.text())
            root.recent = was.recent || []
            root.doc = was.doc || null
        } catch (e) {}
    }

    function start(part) {
        if (!root.used) root.recall()
        root.used = true
        // Open already, but maybe on another workspace: one goes there
        if (root.open) Hyprland.dispatch("hl.dsp.focus({ window = \"title:^Strix$\" })")
        root.open = true
        // A name nobody has opens the first part, and not silently the one from before
        if (part) root.go(root.parts.some(p => p.id === part) ? part : "today")
    }
    onOpenChanged: Sounds.play(root.open ? "open" : "close")
    StrixAppData { id: store; open: root.open }

    IpcHandler {
        target: "app"
        function open(part: string): void { root.start(part) }
        /// Opens a thing by its key, TODO-12
        function thing(key: string): void { root.start(""); root.find(key) }
        // The path may name a heading: setup/stage-1-runbook.md#deviations
        function read(repo: string, path: string): void { root.start(""); root.read(repo, path.split("#")[0], path.split("#")[1] || "") }
        function search(): void { root.start(""); root.searchWanted() }
        function close(): void { root.open = false }
        function isOpen(): bool { return root.open }
        function part(): string { return root.open ? root.part : "" }
    }

    Timer { interval: 300000; running: root.used && !root.open; onTriggered: root.used = false }
    LazyLoader {
        active: root.used

        FloatingWindow {
            id: frame
            visible: root.open
            title: "Strix"
            readonly property var on: {
                const focused = Hyprland.focusedMonitor
                return Quickshell.screens.find(s => focused && s.name === focused.name) || Quickshell.screens[0] || null
            }
            implicitWidth: Math.round(Math.min(1360, (on ? on.width : 1600) * 0.9))
            implicitHeight: Math.round(Math.min(880, (on ? on.height : 1000) * 0.88))
            minimumSize: Qt.size(720, 480)
            // Smoked glass: the compositor blurs what lies behind the window
            color: Theme.smoke(Theme.background)
            onVisibleChanged: if (!visible) root.open = false

            StrixAppWindow { anchors.fill: parent; app: root }
        }
    }
}
