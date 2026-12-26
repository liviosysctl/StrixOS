// Settings: what is open and where, how it is reached and what runs for it. The window itself is
// SettingsWindow.qml, each page is a file of its own (SettingsIndex.qml lists them).
// Opened by strix-settings [PAGE [ROW]] (ipc: settings open), from Search or the system menu; with a
// row the page goes to that row and lights it.
// The window is made when it is first asked for, each page when it is first shown, and all of it is
// given back some time after closing: most sessions see Settings for a minute.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Strix

Scope {
    id: root

    /// The theme picker of the shell
    property var picker
    property bool open: false
    /// "home" is the first page: this machine and what is used most
    property string page: "home"
    /// The row to go to on the page, "" for none. `asked` counts, so the same row can be asked twice
    property string row: ""
    property int asked: 0
    /// The row that was last lit, as a page answered (ipc: settings row)
    property string lit: ""
    /// The window, while there is one: it asks before something that cannot be taken back
    property var window: null
    /// The pages it came from, the last one last: Escape and the arrow go back through them
    property var trail: []
    /// On the way back: the page stands where it was left
    property bool returning: false
    /// The theme repositories, as the Themes page read them
    property var repos: []
    /// The name and the version of the distribution
    property string version: ""
    /// The NixOS below it, with its name
    property string base: ""

    function place(page, row) {
        const to = SettingsIndex.moved[page + "/" + row] || page
        root.page = SettingsIndex.find(to).id
        root.row = row || ""
        root.lit = ""
        root.asked += 1
    }

    /// From outside: a fresh start at a page
    function show(page, row) {
        root.walking = false
        root.trail = []
        root.place(page, row)
        root.used = true
        root.open = true
    }

    /// From inside: the page it leaves is remembered. A page that is on the way already is gone
    /// back to, so the way never runs in circles
    function go(page, row) {
        root.walking = false
        const to = SettingsIndex.find(page).id
        if (to !== root.page) {
            const at = root.trail.indexOf(to)
            root.trail = at >= 0 ? root.trail.slice(0, at) : root.trail.concat([root.page])
        }
        root.place(page, row)
    }

    /// Along the list with the arrows: one step on the way, however far it goes
    property bool walking: false
    function walk(page) {
        if (!root.walking) root.trail = root.trail.concat([root.page])
        root.walking = true
        if (root.trail[root.trail.length - 1] === page) { root.trail = root.trail.slice(0, -1); root.walking = false }
        root.place(page, "")
    }

    /// One page back; false where there is none
    function back() {
        root.walking = false
        if (root.trail.length === 0) return false
        const to = root.trail[root.trail.length - 1]
        root.trail = root.trail.slice(0, -1)
        root.returning = true
        root.place(to, "")
        root.returning = false
        return true
    }

    /// A command that needs root, in a terminal that stays open. `what` names it in the window for as
    /// long as it runs; one at a time, as each may ask for a password
    readonly property bool busy: terminal.running
    property string task: ""
    function asRoot(script, what) {
        if (terminal.running) return
        root.task = what || "A command"
        terminal.command = ["ghostty", "--wait-after-command=true", "-e", "sh", "-c", script]
        terminal.running = true
    }
    /// The terminal of asRoot ended: the pages read what it changed again
    signal ranAsRoot()

    Process {
        id: terminal
        onExited: root.ranAsRoot()
    }

    /// Empties the trash. It runs here and not in the page: a full trash takes longer than the window
    /// stays after closing
    function emptyTrash() { trash.running = true }
    signal trashEmptied()

    Process {
        id: trash
        command: ["strix-storage", "empty-trash"]
        onExited: root.trashEmptied()
    }

    FileView {
        path: "/etc/os-release"
        printErrors: false
        onLoaded: {
            // PRETTY_NAME is the distro and its version, VERSION the NixOS it is built on
            const get = key => { const m = new RegExp("^" + key + '="?([^"\\n]*)"?', "m").exec(text()); return m ? m[1] : "" }
            root.version = get("PRETTY_NAME")
            root.base = get("VERSION") !== "" ? "NixOS " + get("VERSION") : ""
        }
    }

    IpcHandler {
        target: "settings"
        function open(page: string, row: string): void { root.show(page, row) }
        function close(): void { root.open = false }
        function isOpen(): bool { return root.open }
        function page(): string { return root.open ? root.page : "" }
        /// The row that is lit since it was asked for, "" while it is not found or out of sight
        function row(): string { return root.open && root.window && root.window.shows(root.lit) ? root.lit : "" }
        function repositories(): int { return root.repos.length }
    }

    property bool used: false
    Timer {
        interval: 90000
        running: root.used && !root.open
        onTriggered: { root.used = false; sweep.restart() }
    }
    // What the window left behind in the engine goes with it, once it is gone
    Timer { id: sweep; interval: 500; onTriggered: gc() }

    LazyLoader {
        active: root.used

        FloatingWindow {
            id: frame
            visible: root.open
            title: "Settings"
            // One size on every page, on the screen it opens on; hyprland.lua lets it float
            readonly property var on: {
                const focused = Hyprland.focusedMonitor
                return Quickshell.screens.find(s => focused && s.name === focused.name) || Quickshell.screens[0] || null
            }
            readonly property size fit: Qt.size(Math.round(Math.min(1360, (on ? on.width : 1600) * 0.92)),
                Math.round(Math.min(1060, (on ? on.height : 1000) * 0.88)))
            implicitWidth: fit.width
            implicitHeight: fit.height
            // Another scale or resolution (Settings › Display): Hyprland leaves the window where it
            // was, which may be beside the smaller screen, and with it the question whether to keep it
            readonly property string area: on ? on.width + "x" + on.height : ""
            onAreaChanged: if (visible) refit.restart()
            property size placed
            function sized(as) { return Math.abs(width - as.width) < 4 && Math.abs(height - as.height) < 4 }
            Timer {
                id: refit
                interval: 300
                onTriggered: {
                    // A tile, or a size of the user's own that still fits, stays as it is
                    const own = !frame.sized(frame.placed) && !frame.sized(frame.fit)
                    frame.placed = frame.fit
                    if (own && frame.width <= frame.on.width && frame.height <= frame.on.height) return
                    const which = "window = \"title:^(Settings)$\""
                    Hyprland.dispatch("hl.dsp.window.resize({ x = " + frame.fit.width + ", y = " + frame.fit.height + ", exact = true, " + which + " })")
                    Hyprland.dispatch("hl.dsp.window.center({ " + which + " })")
                }
            }
            minimumSize: Qt.size(420, 360)
            // Smoked glass: the compositor blurs what lies behind the window
            color: Theme.smoke(Theme.background)
            onVisibleChanged: { if (visible) placed = fit; else root.open = false }

            SettingsWindow {
                anchors.fill: parent
                settings: root
            }
        }
    }
}
