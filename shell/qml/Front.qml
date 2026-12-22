// What stands in front of the windows, and the one rule for leaving it, the same everywhere:
//   Escape goes one step back (a menu inside a menu, a question, a text typed), and from the first
//   step it closes; it works from the moment a surface is there, whatever has the focus in it.
//   A click beside it closes it. The key that opened it closes it.
//   Opening puts the focus where one types or chooses; closing gives it back to the window.
//   One thing at a time stands in front: what opens takes the place of what was there.
//   Opening and closing sound like a breath, one taking the place of another says nothing, and
//   neither does what is `quiet` (Alt Tab).
// Every surface has a WayOut in its window, which follows that rule; a step inside it is a
// StepBack. This keeps who is in front and which steps are open. A new surface needs those two
// and nothing else, and is then tried by the test of the desktop too (tests/desktop-vm.nix), which
// asks here for all of them:
//   qs -c strix ipc call front surfaces | current | open NAME | isOpen NAME | hears NAME | back | close
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root

    /// The WayOut of what stands in front, or null
    property var top: null
    readonly property string current: root.top ? root.top.name : ""

    /// Every WayOut there is, and the steps that are open (StepBack), the newest last
    property var ways: []
    property var steps: []

    /// How to open a surface whose window is only built while it is open, by its name
    property var offers: ({})
    function offer(name, open) { root.offers = Object.assign({}, root.offers, { [name]: open }) }

    function register(way) { root.ways = root.ways.concat([way]) }
    function forget(way) {
        root.ways = root.ways.filter(w => w !== way)
        root.left(way)
    }

    /// A surface opened: what was in front leaves
    function entered(way) {
        const before = root.top
        if (!before) {
            root.behind = Hyprland.activeToplevel
            root.there = Hyprland.toplevels.values.slice()
        }
        root.top = way
        if (before && before !== way) before.giveWay()
        Qt.callLater(root.breathe)
    }
    function left(way) {
        if (root.top === way) root.top = null
        Qt.callLater(root.breathe)
    }

    /// Whether the last breath was one of opening. Asked once everything has changed that changes
    /// together, so one surface after another is one change and not two
    property bool heard: false
    function breathe() {
        const open = root.top !== null && !root.top.quiet
        if (open === root.heard) return
        root.heard = open
        Sounds.play(open ? "open" : "close")
    }

    function step(which, open) {
        root.steps = root.steps.filter(s => s !== which).concat(open ? [which] : [])
    }
    /// The newest step open in a window, or null
    function stepOf(window) {
        for (let i = root.steps.length - 1; i >= 0; i--)
            if (root.steps[i].window === window) return root.steps[i]
        return null
    }

    /// The window that had the keys before something came in front of it. When a focus grab ends,
    /// Hyprland gives them to the window under the pointer, which need not be the same. One that
    /// opened in the meantime (Settings, from Search) comes before it
    property var behind: null
    property var there: []
    function handBack() { hand.restart() }
    Timer {
        id: hand
        interval: 60
        onTriggered: {
            const window = Hyprland.toplevels.values.filter(w => root.there.indexOf(w) < 0 && w.workspace === Hyprland.focusedWorkspace).pop() || root.behind
            if (root.top || !window || window === Hyprland.activeToplevel) return
            if (Hyprland.toplevels.values.indexOf(window) < 0 || window.workspace !== Hyprland.focusedWorkspace) return
            Hyprland.dispatch("hl.dsp.focus({ window = \"address:0x" + window.address + "\" })")
        }
    }

    /// Escape, wherever it was pressed: for what stands in front
    function back() { if (root.top) root.top.back() }
    function close() { if (root.top) root.top.leave() }

    // Behind the lock screen nothing stays open: what was in front is not there after unlocking
    Connections {
        target: Sounds
        function onLockedChanged() { if (Sounds.locked && root.top && !root.top.stays) root.close() }
    }

    IpcHandler {
        target: "front"
        function current(): string { return root.current }
        /// Every surface, one on a line; the ones on several screens once
        function surfaces(): string {
            return root.ways.reduce((all, w) => all.concat(w.names.filter(n => all.indexOf(n) < 0)), Object.keys(root.offers)).join("\n")
        }
        function isOpen(name: string): bool { return root.ways.some(w => w.open && w.name === name) }
        /// It is there and has the keys
        function hears(name: string): bool { return root.ways.some(w => w.open && w.keyed && w.name === name) }
        function open(name: string): void {
            const way = root.ways.find(w => w.names.indexOf(name) >= 0 && w.here) || root.ways.find(w => w.names.indexOf(name) >= 0)
            if (root.offers[name]) root.offers[name]()
            else if (way) way.asked(name)
        }
        function back(): void { root.back() }
        function close(): void { root.close() }
        /// How many steps Escape would go back before it closes
        function steps(): int { return root.top ? root.steps.filter(s => s.window === root.top.window).length : 0 }
    }
}
