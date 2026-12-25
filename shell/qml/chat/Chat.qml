// The chat: one floating window, like Settings, in which Livio writes with his staff. GLaDOS,
// Wheatley, every core, the turrets, Atlas and P-body each have their own talks here; a project
// holds the talks, the files and the instructions of one matter.
//
// Opened by Super A (ipc: chat toggle). A message of the staff opens its talk (ipc: chat talk ID).
// The window is made when it is first opened and let go a while after it was closed.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Strix
import qs

Scope {
    id: root

    property bool open: false
    property bool used: false
    /// What the window shows: "talk", "project" or "new"
    property string view: "talk"
    /// The file that is open beside the talk, or null
    property var file: null
    /// Everything it knows. The drafts read it from ChatSample
    readonly property ChatSample store: ChatSample {}

    function start() {
        root.used = true
        if (root.open) Hyprland.dispatch("hl.dsp.focus({ window = \"title:^Chat$\" })")
        root.open = true
    }
    onOpenChanged: Sounds.play(root.open ? "open" : "close")

    IpcHandler {
        target: "chat"
        function toggle(): void { if (root.open) root.open = false; else root.start() }
        function open(): void { root.start() }
        function close(): void { root.open = false }
        function isOpen(): bool { return root.open }
        /// One of the drafts, by its name (ChatSample)
        function draft(name: string): void { root.store.play(name); root.view = root.store.view; root.file = root.store.file; root.start() }
    }

    Timer { interval: 300000; running: root.used && !root.open; onTriggered: root.used = false }
    LazyLoader {
        active: root.used

        FloatingWindow {
            id: frame
            visible: root.open
            title: "Chat"
            readonly property var on: {
                const focused = Hyprland.focusedMonitor
                return Quickshell.screens.find(s => focused && s.name === focused.name) || Quickshell.screens[0] || null
            }
            implicitWidth: Math.round(Math.min(1280, (on ? on.width : 1600) * 0.92))
            implicitHeight: Math.round(Math.min(860, (on ? on.height : 1000) * 0.88))
            minimumSize: Qt.size(720, 480)
            color: Theme.smoke(Theme.background)
            onVisibleChanged: if (!visible) root.open = false

            ChatWindow { anchors.fill: parent; app: root }
        }
    }
}
