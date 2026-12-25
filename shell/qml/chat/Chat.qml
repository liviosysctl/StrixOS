// The chat: one floating window, like Settings, in which Livio writes with his staff. GLaDOS,
// Wheatley, every core, the turrets, Atlas and P-body each have their own talks here; a project
// holds the talks, the files and the instructions of one matter.
//
// Opened by Super A (ipc: chat toggle). A message of the staff opens its talk (ipc: chat message ID).
// What it knows is in ChatStore, where one is and what one does in ChatApp. The window is made when
// it is first opened and let go a while after it was closed; what was typed stays.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Strix
import ".."

Scope {
    id: root

    property bool open: false
    property bool used: false

    function start() {
        root.used = true
        // Open already, but maybe on another workspace: one goes there
        if (root.open) Hyprland.dispatch("hl.dsp.focus({ window = \"title:^Chat$\" })")
        root.open = true
        chat.arrive()
    }
    onOpenChanged: Sounds.play(root.open ? "open" : "close")

    ChatApp { id: chat; shown: root.open; onClosing: root.open = false }

    IpcHandler {
        target: "chat"
        function toggle(): void { if (root.open) root.open = false; else root.start() }
        function open(): void { root.start() }
        function close(): void { root.open = false }
        function isOpen(): bool { return root.open }
        /// Opens a talk by its id
        function talk(id: string): void { root.start(); chat.open(id) }
        /// Opens the talk about a message of the staff, or begins it
        function message(id: string): void { root.start(); chat.about(id) }
        /// A new talk with one of the staff
        function staff(id: string): void { root.start(); chat.begin([id]) }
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
            minimumSize: Qt.size(560, 480)
            // Smoked glass: the compositor blurs what lies behind the window
            color: Theme.smoke(Theme.background)
            onVisibleChanged: if (!visible) root.open = false

            ChatWindow { anchors.fill: parent; app: chat }
        }
    }
}
