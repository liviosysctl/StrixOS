// The games of Steam on this machine: what is installed, when each was last played and for how long,
// from the files Steam keeps. Read when a widget comes and again when Steam writes them.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    /// { id, name, cover, last (a date or null), minutes, lately (minutes in the last two weeks) }, the last played first
    property var list: []
    /// "looking", "none" without Steam or without a game, "ready"
    property string state: "looking"

    readonly property string steam: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/Steam"
    property var installed: []
    property var played: ({})

    function play(id) { Quickshell.execDetached(["xdg-open", "steam://rungameid/" + id]) }

    onOnChanged: if (on) { find.running = true; if (record.path !== "") record.reload() }
    function merge() {
        const list = root.installed.map(g => {
            const p = root.played[g.id] || {}
            return { id: g.id, name: g.name, cover: g.cover, last: p.last ? new Date(p.last * 1000) : null, minutes: p.minutes || 0, lately: p.lately || 0 }
        }).sort((a, b) => (b.last || 0) - (a.last || 0) || (a.name < b.name ? -1 : 1))
        root.state = list.length ? "ready" : "none"
        if (JSON.stringify(list) !== JSON.stringify(root.list)) root.list = list
    }
    Process {
        id: find
        command: ["sh", Quickshell.shellPath("widgets/read/games.sh"), root.steam]
        stdout: StdioCollector {
            onStreamFinished: {
                root.installed = text.split("\n").map(l => l.split("|")).filter(f => f.length === 3).map(f => ({ id: f[0], name: f[1], cover: f[2] }))
                root.merge()
                user.running = true
            }
        }
    }
    // The person who played last on this machine
    Process {
        id: user
        command: ["sh", "-c", "ls -t \"$1\"/userdata/*/config/localconfig.vdf 2>/dev/null | head -n 1", "sh", root.steam]
        stdout: StdioCollector { onStreamFinished: record.path = text.trim() }
    }
    FileView {
        id: record
        path: ""
        printErrors: false
        watchChanges: root.on
        // Steam writes it many times while a game runs
        onFileChanged: again.restart()
        onLoaded: { root.played = root.read(text()); root.merge() }
    }
    Timer { id: again; interval: 5000; onTriggered: record.reload() }

    /// The times of play in localconfig.vdf: Software / Valve / Steam / apps / id
    function read(text) {
        const out = {}, path = []
        let name = ""
        for (const raw of text.split("\n")) {
            const line = raw.trim()
            if (line === "{") { path.push(name.toLowerCase()); continue }
            if (line === "}") { path.pop(); continue }
            const m = /^"([^"]*)"(?:\s+"(.*)")?$/.exec(line)
            if (!m) continue
            if (m[2] === undefined) { name = m[1]; continue }
            if (path.length < 2 || path[path.length - 2] !== "apps" || path.indexOf("steam") < 0) continue
            const app = out[path[path.length - 1]] || (out[path[path.length - 1]] = {})
            if (m[1] === "LastPlayed") app.last = Number(m[2])
            else if (m[1] === "Playtime") app.minutes = Number(m[2])
            else if (m[1] === "Playtime2wks") app.lately = Number(m[2])
        }
        return out
    }
}
