// The files opened last, from the list every program of the desktop writes (recently-used.xbel).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    /// { path, name, folder, at }, the newest first
    property var list: []

    onOnChanged: if (on) store.reload()
    FileView {
        id: store
        path: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/recently-used.xbel"
        printErrors: false
        watchChanges: root.on
        onFileChanged: again.restart()
        onLoaded: {
            const home = Quickshell.env("HOME"), out = []
            const entry = /<bookmark ([^>]*)>/g
            for (let m = entry.exec(text()); m; m = entry.exec(text())) {
                const get = key => (new RegExp("\\b" + key + "=\"([^\"]*)\"").exec(m[1]) || [])[1] || ""
                const href = get("href")
                if (!href.startsWith("file://")) continue
                let path = href.slice(7).replace(/&amp;/g, "&").replace(/&apos;/g, "'").replace(/&quot;/g, "\"")
                try { path = decodeURIComponent(path) } catch (e) { continue }
                // What programs keep for themselves is no document of anybody
                if (/\/\.(cache|config|local)\//.test(path) || path.startsWith("/tmp/") || path.startsWith("/nix/")) continue
                const parts = path.replace(/\/$/, "").split("/"), name = parts.pop(), folder = parts.join("/")
                out.push({ path: path, name: name, folder: folder === home ? "Home" : folder.startsWith(home + "/") ? folder.slice(home.length + 1) : folder, at: new Date(get("modified") || get("visited") || get("added")) })
            }
            root.list = out.sort((a, b) => b.at - a.at).slice(0, 30)
        }
    }
    Timer { id: again; interval: 400; onTriggered: store.reload() }
}
