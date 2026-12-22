pragma Singleton
// Which program opens what, as the desktop has it: his own choice first, then that of the system.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    function env(name, or_) { return Quickshell.env(name) || or_ }
    readonly property string home: env("XDG_CONFIG_HOME", env("HOME", "") + "/.config")

    /// The id of the desktop entry for a type, or ""
    function of(type) { return own.of[type] || system.of[type] || "" }

    component Table: FileView {
        property var of: ({})
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const out = {}
            let inside = false
            for (const line of text().split("\n")) {
                if (line.startsWith("[")) inside = line.trim() === "[Default Applications]"
                const at = line.indexOf("=")
                if (inside && at > 0) out[line.slice(0, at).trim()] = line.slice(at + 1).split(";")[0].trim().replace(/\.desktop$/, "")
            }
            of = out
        }
    }
    Table { id: own; path: root.home + "/mimeapps.list" }
    Table { id: system; path: "/etc/xdg/mimeapps.list" }
}
