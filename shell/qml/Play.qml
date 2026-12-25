// Game mode: while Livio plays, Aperture keeps out of the way. It is on by itself while the
// window in front fills its screen (a game, also a film in full screen) or GameMode runs (Steam's
// games ask for it), and by hand (Super Shift G, the menu's "Game mode", `qs ipc call play
// toggle`). It goes off twenty seconds after the last of these ends, so a quick Alt Tab does not
// bring the staff down.
//
// While it is on (each place asks `Play.active`):
//   ApModel      does not ask the lab for news and announces nothing; what came meanwhile is
//                said afterwards in one short line of GLaDOS
//   ApStage      plays no cues on the desktop, so no figure comes down and nothing is read aloud
//   ApVoice      starts no voice and does not warm the model on the graphics card
//   Desks        Aperture does not come down by itself; the key and the mark in the bar open it
//                as always
//   StaffCursors their pointers stay away
//   Notifs       only critical messages pop up (an outage: anger, turrets), small, silent, and
//                they go away by themselves; the rest waits in the panel
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root

    property bool manual: false
    property bool fullscreen: false
    property bool gamemode: false
    readonly property bool wanted: manual || fullscreen || gamemode
    /// Game mode as the shell keeps it: on at once, off a while after
    property bool active: false
    onWantedChanged: {
        if (wanted) { linger.stop(); root.active = true }
        else if (root.manual === false) linger.restart()
    }
    Timer { id: linger; interval: 20000; onTriggered: root.active = root.wanted }
    onManualChanged: if (!manual && !wanted) { linger.stop(); root.active = false }

    // Whether the workspace in front has a window in full screen
    Process {
        id: front
        command: ["hyprctl", "-j", "activeworkspace"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.fullscreen = !!JSON.parse(text).hasfullscreen } catch (e) { }
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (["fullscreen", "workspace", "focusedmon", "activewindowv2", "closewindow"].indexOf(event.name) >= 0 && !front.running)
                front.running = true
        }
    }
    // Whether GameMode runs; where it is not installed this stays off
    Process {
        id: gm
        command: ["sh", "-c", "command -v gamemoded >/dev/null && gamemoded -s"]
        stdout: StdioCollector { onStreamFinished: root.gamemode = /is active/.test(text) }
    }
    Timer { interval: 15000; running: true; repeat: true; triggeredOnStart: true; onTriggered: if (!gm.running) gm.running = true }

    IpcHandler {
        target: "play"
        function toggle(): void {
            root.manual = !root.manual
            Sounds.switched(root.manual)
            Pill.say("gamepad-2", root.manual ? "Game mode is on" : "Game mode is off")
        }
        function isActive(): bool { return root.active }
    }
}
