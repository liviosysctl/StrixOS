// The Strix app on the PC: one window for what this computer can get and become. At the left its
// parts: the store and the update of the system itself. Neither needs an account.
// The look is StrixUI's, in the theme of the session.
//
// Opened by strix-app [PART] (ipc: app open), from Search as "Strix" among the apps. The window is
// made when it is first opened and let go a while after it was closed.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    property bool used: false

    readonly property var parts: [
        { id: "store", title: "Store", icon: "package", wide: 880 },
        { id: "update", title: "Update", icon: "refresh-cw", wide: 880 }
    ]
    property string part: "store"
    /// The view inside a part that has several: an app of the store
    property string view: ""
    /// What was looked at before, newest last, for the way back
    property var past: []
    readonly property bool canBack: root.past.length > 0

    function place() { return { part: root.part, view: root.view } }
    function leave() { root.past = root.past.concat([root.place()]).slice(-40) }
    function go(part, view) {
        if (!root.parts.some(p => p.id === part)) return
        if (part !== root.part || (view || "") !== root.view) root.leave()
        root.part = part
        root.view = view || ""
    }
    function back() {
        if (!root.canBack) return
        const was = root.past[root.past.length - 1]
        root.past = root.past.slice(0, -1)
        root.part = was.part
        root.view = was.view
    }

    Connections { target: Updater; function onWanted() { root.start("update") } }
    Connections { target: StrixAppStoreShelf; function onWanted(attr) { root.start("store"); if (attr !== "") root.go("store", attr) } }

    function start(part) {
        root.used = true
        // Open already, but maybe on another workspace: one goes there
        if (root.open) Hyprland.dispatch("hl.dsp.focus({ window = \"title:^Strix$\" })")
        root.open = true
        // A name nobody has opens the first part, and not silently the one from before
        if (part) root.go(root.parts.some(p => p.id === part) ? part : root.parts[0].id)
    }
    onOpenChanged: Sounds.play(root.open ? "open" : "close")

    IpcHandler {
        target: "app"
        function open(part: string): void { root.start(part) }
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
