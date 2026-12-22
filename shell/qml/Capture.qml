// Choosing what to take of the screen: a picture, one to draw on, the words in it, a colour or a
// recording. strix-capture (packages/desk) takes a still of every screen and calls `choose` here;
// this shows the stills over everything, so a menu that was open is still there, and answers with
// `strix-capture take`. A click takes the window under the pointer, a drag a region, Enter the
// whole screen; a colour is what was clicked.
//
// Keys: 1 to 5 or Tab for what it becomes, Left and Right walk through the windows, R the region of
// the last time, W once more in three seconds, Space moves a region while it is drawn, Escape out.
// How colours are written, which sound a recording has and the region of the last time are kept by
// Captures.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Strix

Scope {
    id: root

    property bool open: false
    /// What it becomes: the id of one of `modes`
    property string mode: "region"
    /// By the name of a screen, its windows from the top: { x, y, w, h, title }
    property var windows: ({})
    /// The screen that had the focus: it has the bar with the choices, and the keys
    property string here: ""

    readonly property var modes: [
        { id: "region", name: "Picture", iconName: "crop" },
        { id: "annotate", name: "Draw", iconName: "pencil" },
        { id: "text", name: "Text", iconName: "type" },
        { id: "colour", name: "Colour", iconName: "pipette" },
        { id: "record", name: "Record", iconName: "video" }
    ]
    readonly property string stills: "file://" + Quickshell.env("XDG_RUNTIME_DIR") + "/strix/capture/"

    // ---------------------------------------------------------------- choosing
    Component.onCompleted: Front.offer("capture", () => Quickshell.execDetached(["strix-capture", "region"]))

    function next(step) {
        const at = root.modes.findIndex(m => m.id === root.mode)
        root.mode = root.modes[(at + step + root.modes.length) % root.modes.length].id
    }

    /// `box` in the measure of the screen (`whole` for all of it), `by` how many pixels of the still one of them is
    function take(screen, box, by) {
        if (box.w < 1 || box.h < 1) return
        if (root.mode !== "colour" && !box.whole) Captures.keep("last", { screen: screen, x: box.x, y: box.y, w: box.w, h: box.h })
        // A recording is of the screen itself, everything else a part of the still
        const s = root.mode === "record" ? 1 : by
        const x = Math.round(box.x * s), y = Math.round(box.y * s)
        const area = x + "," + y + " " + Math.max(1, Math.round((box.x + box.w) * s) - x) + "x" + Math.max(1, Math.round((box.y + box.h) * s) - y)
        const command = ["strix-capture", "take", root.mode, screen, area]
        root.open = false
        Front.handBack()
        // The bar and the stills must be off the screen before it is recorded
        if (root.mode === "record") later.run(command)
        else Quickshell.execDetached(command)
    }
    function cancel() {
        if (!root.open) return
        root.open = false
        Front.handBack()
        Quickshell.execDetached(["strix-capture", "thaw"])
    }

    Timer {
        id: later
        property var command: []
        function run(command) { later.command = command; restart() }
        interval: 150
        onTriggered: Quickshell.execDetached(later.command)
    }

    // Once more in three seconds, for what is only there while the pointer is on it
    property int left: 0
    function wait() {
        root.cancel()
        root.left = 3
        Pill.say("clock", "3")
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.left > 0
        onTriggered: {
            root.left--
            if (root.left > 0) Pill.say("clock", String(root.left))
            else away.restart()
        }
    }
    // The figure is not to be in the picture
    Timer { id: away; interval: 50; onTriggered: { Pill.hush(); shoot.restart() } }
    Timer { id: shoot; interval: Theme.durBase + 80; onTriggered: Quickshell.execDetached(["strix-capture", root.mode]) }

    IpcHandler {
        target: "capture"
        /// `windows` as strix-capture writes them, JSON
        function choose(mode: string, windows: string): void {
            root.windows = JSON.parse(windows)
            root.mode = root.modes.some(m => m.id === mode) ? mode : "region"
            root.here = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : Quickshell.screens[0].name
            root.left = 0
            root.open = true
        }
        function isOpen(): bool { return root.open }
        function current(): string { return root.mode }
        function close(): void { root.cancel() }
    }

    // ---------------------------------------------------------------- a recording that runs
    /// The region of it in the measure of the desktop, { x, y, w, h }, or null
    property var recorded: null
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/recording"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const at = text().trim().match(/ (\d+),(\d+) (\d+)x(\d+)$/)
            root.recorded = at ? { x: Number(at[1]), y: Number(at[2]), w: Number(at[3]), h: Number(at[4]) } : null
        }
        onLoadFailed: root.recorded = null
    }
    // A line around it, outside of what is in the picture. The pointer goes through
    Variants {
        model: root.recorded ? Quickshell.screens : []
        PanelWindow {
            id: around
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "strix-recording"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            mask: Region {}
            Rectangle {
                visible: root.recorded !== null
                // One more than its line, so no part of a pixel of it is recorded
                readonly property int off: border.width + 1
                x: root.recorded ? root.recorded.x - around.modelData.x - off : 0
                y: root.recorded ? root.recorded.y - around.modelData.y - off : 0
                width: root.recorded ? root.recorded.w + 2 * off : 0
                height: root.recorded ? root.recorded.h + 2 * off : 0
                color: "transparent"
                border { width: Theme.lineBold; color: Theme.error }
            }
        }
    }

    Variants {
        id: screens
        model: Quickshell.screens

        LazyLoader {
            id: loader
            required property var modelData
            active: root.open

            PanelWindow {
                id: win
                screen: loader.modelData
                readonly property bool here: loader.modelData.name === root.here
                WlrLayershell.namespace: "strix-capture"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: win.here ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                exclusionMode: ExclusionMode.Ignore
                anchors { top: true; bottom: true; left: true; right: true }
                color: "transparent"

                CaptureScreen {
                    id: view
                    anchors.fill: parent
                    capture: root
                    name: loader.modelData.name
                    here: win.here
                }
                // One way out for all the screens: the one with the keys has it
                WayOut {
                    name: "capture"
                    names: []
                    open: root.open && win.here
                    quiet: true
                    here: win.here
                    first: view
                    onDismissed: root.cancel()
                }
            }
        }
    }
}
