// The desktops and Hyprland's workspaces: desktop 1 is workspace 1. Everything in the shell
// that names a desktop asks here for the workspace.
//
// Aperture, GLaDOS's sheet (Aperture.qml), comes down over the screen in front with Super Page Up
// and goes up again; it is open or not here. Desktop 0, the workspace left of the first one with
// its own guest theme, was given up for it on 19.12.2026.
//
// Aperture has keys of its own, Super Alt and a key: those of shell/menu.toml and those the
// assistant added (`strix-search aperture`). Hyprland binds them inside its submap "aperture",
// which is entered here while Aperture is down, and hands each to the shell as a global shortcut;
// Aperture does what it says.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Strix.Shell

Singleton {
    id: root

    /// The workspace of the desktop with this number (1 is the first): they are the same since
    /// Desktop 0 went (19.12.2026); everything still asks here
    function workspace(number) { return number }
    function number(workspace) { return workspace }

    /// Aperture, GLaDOS's sheet, is down (Aperture.qml), and on which screen
    property bool apertureOpen: false
    property var apertureScreen: null
    /// By hand it always opens, over a film or a game too: whoever presses the key means it. What
    /// comes by itself keeps out of a game (Play, asked by ApStage and ApModel)
    function toggleAperture() { if (root.apertureOpen) root.apertureOpen = false; else root.openAperture() }
    /// Down over the screen in front, where one looks
    function openAperture() {
        if (!root.apertureOpen) root.apertureScreen = root.front()
        root.apertureOpen = true
    }
    function front() {
        const name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
        return Quickshell.screens.find(s => s.name === name) || Quickshell.screens[0] || null
    }
    // Its screen was switched off or pulled out: it would stay open where nobody sees it, and the
    // next press of the key would only close it
    Connections {
        target: Quickshell
        function onScreensChanged() { if (root.apertureOpen && Quickshell.screens.indexOf(root.apertureScreen) < 0) root.apertureOpen = false }
    }
    /// Kept for the bar and the rail: their mark of Aperture
    readonly property bool atZero: root.apertureOpen
    function goZero() { root.toggleAperture() }
    function go(number) { Hyprland.dispatch("hl.dsp.focus({ workspace = " + root.workspace(number) + " })") }

    onApertureOpenChanged: root.submap()

    /// Nothing on the shell rests any more on its own; kept for what still asks
    property bool resting: false
    function wake() {}

    function submap() { Hyprland.dispatch("hl.dsp.submap(\"" + (root.apertureOpen ? "aperture" : "reset") + "\")") }

    /// The keys of Desktop 0: { name, keys, title, act, arg, run, by }
    property var keys: []
    property string appid: "strix"
    /// A key of Desktop 0 was pressed: the desk in front shows it and does it
    /// Cues for the stage of Aperture arrived over IPC, as JSON
    signal staged(string cues)
    signal pressed(var key)
    /// The assistant added a key: the desk says so, with a way back
    signal added(var key)

    function loadKeys() {
        search.call("desk_keys", {}, r => {
            if (!r) return
            const before = root.keys.map(k => k.name)
            root.appid = r.appid
            // What the service leaves out when it is empty
            root.keys = r.keys.map(k => Object.assign({ arg: "", run: [], by: "" }, k))
            if (!root.keysRead) { root.keysRead = true; return }
            for (const k of r.keys) if (k.by && before.indexOf(k.name) < 0) root.added(k)
        })
    }
    property bool keysRead: false

    function press(key) {
        // A command line runs as an app of the session, as every key of Strix starts one
        if (key.act === "run" && key.run.length > 0) Quickshell.execDetached(["uwsm", "app", "--"].concat(key.run))
        root.pressed(key)
    }
    /// Takes a key of the assistant away again
    function undo(key) {
        search.call("aperture_remove", { id: key.name.replace(/^own-/, "") }, () => Quickshell.execDetached(["hyprctl", "reload"]))
    }

    Variants {
        model: root.keys
        GlobalShortcut {
            required property var modelData
            appid: root.appid
            name: modelData.name
            description: modelData.title
            onPressed: root.press(modelData)
        }
    }

    Backend {
        id: search
        service: "search"
        // The service starts with the session too: ask again for half a minute
        onFailed: (method, message) => { if (method === "desk_keys" && keysAgain.left-- > 0) keysAgain.restart() }
    }
    Timer {
        id: keysAgain
        property int left: 15
        interval: 2000
        onTriggered: root.loadKeys()
    }

    // The assistant writes its keys there; Hyprland reads them again, the shell here
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/" + root.appid + "/aperture.json"
        watchChanges: true
        printErrors: false
        onFileChanged: root.loadKeys()
    }

    // After a reload of its configuration Hyprland is out of the submap
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") root.submap()
        }
    }
    // The guest theme of the old Desktop 0 may still be up from before: it goes
    Backend { id: session; service: "theme"; onFailed: () => {} }
    Component.onCompleted: { session.call("visit", { visit: false }, () => {}); root.submap(); root.loadKeys() }

    // For scripts and the assistant: what the keys do, without the keys
    IpcHandler {
        target: "aperture"
        function toggle(): void { root.toggleAperture() }
        // Not "show": qs takes that word of a call for a command of its own and prints its help
        function enter(): void { root.openAperture() }
        function hide(): void { root.apertureOpen = false }
        function isOpen(): bool { return root.apertureOpen }
        /// Plays cues on the stage of Aperture (ApStage): a JSON list of scenes
        function play(cues: string): void { root.staged(cues) }
        function ask(text: string): void { root.pressed({ name: "", keys: "", title: "Ask GLaDOS", act: "ask", arg: text, run: [] }) }
        function open(plate: int): void { root.pressed({ name: "", keys: "", title: "Open a plate", act: "open", arg: String(plate), run: [] }) }
        function back(): void { root.pressed({ name: "", keys: "", title: "Back to the desk", act: "back", arg: "", run: [] }) }
        function replay(): void { root.pressed({ name: "", keys: "", title: "Wall forward again", act: "replay", arg: "", run: [] }) }
        function keys(): string { return JSON.stringify(root.keys) }
        /// As if the key with this name was pressed (desk-open-3, own-lights)
        function press(name: string): void {
            const key = root.keys.find(k => k.name === name)
            if (key) root.press(key)
        }
    }
}
