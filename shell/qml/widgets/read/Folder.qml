// The pictures of a file or a folder, by name. A folder is watched: what is put into it or taken out
// shows by itself.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Item {
    id: root

    /// A file or a folder; ~ is the home folder
    property string path: ""
    property var list: []
    /// "none" without a path, "looking", "missing", "empty", "ready"
    property string state: path === "" ? "none" : "looking"

    readonly property string full: path.replace(/^file:\/\//, "").replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    // A path that is being typed changes with every letter
    onFullChanged: soon.restart()
    Component.onCompleted: look()
    Timer { id: soon; interval: 250; onTriggered: root.look() }
    function look() {
        soon.stop()
        if (root.full === "") { root.list = []; root.state = "none"; watch.folder = ""; return }
        find.running = false
        // The path is set here, not bound: a binding may still hold the one before
        find.command = ["sh", "-c", find.script, "sh", root.full]
        find.running = true
    }
    Process {
        id: find
        readonly property string script: "[ -e \"$1\" ] || exit 3; find -L \"$1\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.avif' \\) | sort | head -n 2000"
        stdout: StdioCollector { id: out }
        onExited: code => {
            const found = out.text.split("\n").filter(l => l !== "")
            if (JSON.stringify(found) !== JSON.stringify(root.list)) root.list = found
            root.state = code === 3 ? "missing" : found.length ? "ready" : "empty"
            const folder = code === 3 || found.length === 1 && found[0] === root.full ? "" : "file://" + encodeURI(root.full).replace(/#/g, "%23").replace(/\?/g, "%3F")
            if (String(watch.folder) !== folder) watch.folder = folder
        }
    }
    FolderListModel {
        id: watch
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif"]
        caseSensitive: false
        showDirs: false
        onCountChanged: if (String(folder) !== "" && root.state !== "looking") soon.restart()
    }
}
