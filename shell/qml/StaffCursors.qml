// The staff on this desktop: when one of them points at something, or works here after Livio said
// yes, its own pointer goes there in its colour (StaffCursor), and while it works a bar at the
// lower edge says who does what, with the button that stops it (StaffBar).
//
// strix-assistant writes where they are to $XDG_RUNTIME_DIR/strix/cursors.json
// (packages/assistant/src/desktop/cursors.rs), in the layout pixels of Hyprland. The pointers never
// take a click, and Livio's own is moved only while one of them clicks. A pointer that waits for
// nothing goes by itself after a while.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    /// How long a pointer stays that neither works nor asks
    readonly property int stay: 9000
    property var told: ({})
    property double now: 0
    /// Each member with its { x, y, label, asks, acting, at }; nobody without the service, which
    /// is the one that acts
    readonly property var all: assistant.connected ? told : ({})
    readonly property var working: Object.keys(all).filter(who => all[who].acting !== "")

    function points(who) {
        const one = root.all[who]
        return !!one && typeof one.x === "number" && (one.acting !== "" || one.asks || root.now < one.at + root.stay)
    }
    readonly property bool pointing: Object.keys(all).some(points)

    Backend { id: assistant; service: "assistant"; onFailed: () => {} }

    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/cursors.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            // Read while it is being written: the next change brings it whole
            try { root.told = JSON.parse(text()) } catch (e) { return }
            root.now = Date.now()
            gone.restart()
        }
        onLoadFailed: root.told = ({})
    }
    Timer { id: gone; interval: root.stay; onTriggered: root.now = Date.now() }

    Presence { id: presence; open: root.pointing && !Play.active }

    Variants {
        model: presence.present ? Quickshell.screens : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "strix-staff-cursors"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            mask: Region {}

            Repeater {
                model: Object.keys(Staff.names)
                StaffCursor {
                    required property string modelData
                    who: modelData
                    one: root.points(modelData) ? root.all[modelData] : null
                    area: Qt.rect(win.modelData.x, win.modelData.y, win.width, win.height)
                }
            }
        }
    }

    StaffBar {
        all: root.all
        working: root.working
        onStopped: root.stop()
    }

    /// Ends everything the staff do on this desktop
    function stop() { assistant.call("cursors_stop", {}) }
    // The key (menu.toml)
    IpcHandler {
        target: "cursors"
        function stop(): void { root.stop() }
    }
}
