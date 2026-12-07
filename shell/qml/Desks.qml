// The desktops and Hyprland's workspaces. Desktop 0, the desktop of the assistant, lies left of
// the first one: it is Hyprland's workspace 1, and the desktops people count from 1 are the
// workspaces from 2 (shell/hypr/hyprland.lua). Everything in the shell that names a desktop asks
// here for the workspace.
//
// While Desktop 0 is in front, the session shows its guest theme (Aperture, the design system of
// that desktop) instead of the god: terminal, apps and the shell follow, as with every change of theme. The
// wallpaper makes room for the desktop itself (DeskZero).
//
// Desktop 0 has keys of its own, Super Alt and a key: those of shell/menu.toml and those the
// assistant added (`strix-search aperture`). Hyprland binds them inside its submap "aperture",
// which is entered here while Desktop 0 is in front, and hands each to the shell as a global
// shortcut; the desk in front shows the key and does what it says (DeskZero).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Strix.Shell

Singleton {
    id: root

    /// Hyprland's workspace of Desktop 0
    readonly property int zero: 1

    /// The workspace of the desktop with this number (1 is the first)
    function workspace(number) { return number + root.zero }
    /// The number of the desktop on this workspace: 0 for Desktop 0, below for what is none
    function number(workspace) { return workspace - root.zero }

    /// Desktop 0 is the one in front. Not named onZero: beside the property `zero` QML would read
    /// that as the handler of a signal and leave the property unset.
    readonly property bool atZero: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === root.zero
    /// Desktop 0 is what this screen shows
    function zeroOn(screen) {
        const monitor = Hyprland.monitorFor(screen)
        return !!monitor && !!monitor.activeWorkspace && monitor.activeWorkspace.id === root.zero
    }

    function goZero() { Hyprland.dispatch("hl.dsp.focus({ workspace = " + root.zero + " })") }
    function go(number) { Hyprland.dispatch("hl.dsp.focus({ workspace = " + root.workspace(number) + " })") }

    /// The guest theme follows a moment later: a session passes Desktop 0 as it starts, and a
    /// quick way across it should not turn every app twice. The keys follow at once.
    onAtZeroChanged: { settle.restart(); root.submap(); if (root.atZero) root.wake() }

    /// Nobody has moved the pointer or pressed a key on Desktop 0 for a while: what moves there on
    /// its own (the breath of the lens, the running marks, the ring of ZeroMark) ends its round and
    /// holds still. A screen with anything moving is drawn again every frame, all of it, and
    /// Hyprland blurs behind the bar again each time: for a desk nobody uses, that is all waste.
    property bool resting: false
    /// Someone uses Desktop 0: it moves again, and rests some seconds after the last time
    function wake() {
        if (root.resting) root.resting = false
        rest.restart()
    }
    Timer { id: rest; interval: 10000; onTriggered: root.resting = true }

    function submap() { Hyprland.dispatch("hl.dsp.submap(\"" + (root.atZero ? "aperture" : "reset") + "\")") }

    /// The keys of Desktop 0: { name, keys, title, act, arg, run, by }
    property var keys: []
    property string appid: "strix"
    /// A key of Desktop 0 was pressed: the desk in front shows it and does it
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
    Timer {
        id: settle
        interval: 120
        onTriggered: session.call("visit", { visit: root.atZero }, () => {})
    }

    Backend {
        id: session
        service: "theme"
        // The session's service is not there yet: ask again, for half a minute. What it refuses
        // goes to the journal.
        onFailed: (method, message) => {
            if (method !== "visit") return
            if (message !== "not connected") console.warn("Desktop 0: the guest theme does not follow: " + message)
            else if (again.left > 0) again.restart()
        }
    }
    Timer {
        id: again
        property int left: 30
        interval: 1000
        onTriggered: { left--; settle.restart() }
    }

    // A shell that starts again says where it is: the guest may still be up from before
    Component.onCompleted: { settle.restart(); root.submap(); root.loadKeys() }

    // For scripts and the assistant: what the keys do, without the keys
    IpcHandler {
        target: "aperture"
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
