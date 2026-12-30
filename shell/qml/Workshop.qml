// The window Workshop, a program of its own beside the shell, with the same parts and the same light:
//   qs -p /etc/xdg/quickshell/strix/Workshop.qml
// A dashboard: what is being tested, what waits for a yes, the sessions of Claude Code, the runs before and the usage. A
// press enlarges a tile. Its command strix-workshop (packages/workshop) opens it and gives it, by WORKSHOP_HELPER, the
// program that knows all that.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Strix
import Strix.Shell

ShellRoot {
    id: root
    settings.watchFiles: false

    /// Less motion, as set on the desktop (Settings, Display)
    property bool calm: false
    Binding { target: Theme; property: "reducedMotion"; value: root.calm }

    ThemeFile { path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/theme/tokens.json"; blockLoading: true }
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/desktop.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.calm = JSON.parse(text()).motion === false } catch (e) {} }
    }

    Component.onCompleted: WorkshopStore.page = Quickshell.env("WORKSHOP_PAGE") ?? ""

    // `strix-workshop` once more, or a message on the desktop: the window there is shows it
    IpcHandler {
        target: "workshop"
        function page(name: string): void { WorkshopStore.page = name }
        function front(name: string): void { WorkshopStore.page = name; Hyprland.dispatch("hl.dsp.focus({ window = \"class:^" + Quickshell.env("QS_APP_ID") + "$\" })") }
        function machine(id: string): void { WorkshopStore.page = "tests"; WorkshopStore.machine = id }
    }

    FloatingWindow {
        title: "Workshop"
        implicitWidth: 1600
        implicitHeight: 1000
        minimumSize: Qt.size(1400, 900)
        color: Theme.background
        // A run goes on without the window
        onVisibleChanged: if (!visible) Qt.quit()
        WorkshopWindow { anchors.fill: parent }
    }
}
