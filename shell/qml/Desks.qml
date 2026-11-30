// The desktops and Hyprland's workspaces. Desktop 0, the desktop of the assistant, lies left of
// the first one: it is Hyprland's workspace 1, and the desktops people count from 1 are the
// workspaces from 2 (shell/hypr/hyprland.lua). Everything in the shell that names a desktop asks
// here for the workspace.
//
// While Desktop 0 is in front, the session shows its guest theme (Aperture, the design system of
// that desktop) instead of the god: terminal, apps and the shell follow, as with every change of theme. The
// wallpaper makes room for the desktop itself (DeskZero).
pragma Singleton
import QtQuick
import Quickshell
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

    /// Desktop 0 is the one in front
    readonly property bool onZero: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === root.zero
    /// Desktop 0 is what this screen shows
    function zeroOn(screen) {
        const monitor = Hyprland.monitorFor(screen)
        return !!monitor && !!monitor.activeWorkspace && monitor.activeWorkspace.id === root.zero
    }

    function goZero() { Hyprland.dispatch("hl.dsp.focus({ workspace = " + root.zero + " })") }
    function go(number) { Hyprland.dispatch("hl.dsp.focus({ workspace = " + root.workspace(number) + " })") }

    /// The guest theme follows a moment later: a session passes Desktop 0 as it starts, and a
    /// quick way across it should not turn every app twice
    onOnZeroChanged: settle.restart()
    Timer {
        id: settle
        interval: 120
        onTriggered: session.call("visit", { visit: root.onZero }, () => {})
    }

    Backend {
        id: session
        service: "theme"
        // The session's service is not there yet: ask again, for half a minute
        onFailed: (method, message) => { if (method === "visit" && message === "not connected" && again.left > 0) again.restart() }
    }
    Timer {
        id: again
        property int left: 30
        interval: 1000
        onTriggered: { left--; settle.restart() }
    }

    // A shell that starts again says where it is: the guest may still be up from before
    Component.onCompleted: settle.restart()
}
