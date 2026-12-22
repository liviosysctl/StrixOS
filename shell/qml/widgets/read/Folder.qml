// The pictures of a file or a folder, by name; looked up when asked, not watched.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    /// A file or a folder; ~ is the home folder
    property string path: ""
    property var list: []
    /// "none" without a path, "missing", "empty", "ready"
    property string state: path === "" ? "none" : "looking"

    readonly property string full: path.replace(/^file:\/\//, "").replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    onFullChanged: look()
    Component.onCompleted: look()
    function look() {
        if (root.full === "") { root.list = []; root.state = "none"; return }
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
            root.list = out.text.split("\n").filter(l => l !== "")
            root.state = code === 3 ? "missing" : root.list.length ? "ready" : "empty"
        }
    }
}
