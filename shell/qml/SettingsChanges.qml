// What was changed in Settings (strix-history), as rows with Undo: on History by day, on the first
// page the last few. Only the newest change of a page can be undone, older ones would take back
// what came after them. The files come back as they were and the desktop reads them again.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

Item {
    id: root

    property bool active: false
    /// Every change, newest first; null until it was read
    property var list: null
    readonly property var pages: ({ "Display": "display", "Input": "input", "Power": "power", "Hotkeys": "hotkeys", "Desktop": "themes", "Default apps": "apps" })

    function icon(entry) { return SettingsIndex.find(root.pages[entry.page] || "").icon || "history" }
    function undo(entry) { Quickshell.execDetached(["strix-history", "undo", String(entry.id)]) }

    visible: false
    onActiveChanged: if (active) read.running = true
    Component.onCompleted: if (active) read.running = true

    Process {
        id: read
        command: ["strix-history", "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.list = JSON.parse(text) } catch (e) { root.list = [] } }
        }
    }
    // A change made meanwhile, or an undo, shows at once
    FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/history/log.json"
        watchChanges: true
        printErrors: false
        onFileChanged: if (root.active) read.running = true
    }
}
