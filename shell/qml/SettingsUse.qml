// What fills the disk of the system, for Settings › Storage: the disks themselves, the trash, the
// snapshots and the versions (strix-storage), and measured beside them the system in /nix/store and
// what the home holds. The disks are read again when one is plugged in or pulled out. Measuring reads
// the whole home, so it runs at the lowest priority, only while the page is on screen, and not again
// within ten minutes.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    property bool active: false
    /// As strix-storage tells it, null until it was read
    property var info: null
    /// Bytes by path under the home; null while it was never measured
    property var home: null
    property real store: -1
    property double measured: 0
    /// Stopped half way: what it said until then does not count
    property bool cut: false

    readonly property string dir: Quickshell.env("HOME") || ""
    readonly property bool ready: root.info !== null && root.home !== null && root.store >= 0
    readonly property bool measuring: folders.running || system.running

    /// What was counted is more than what is used
    readonly property bool packed: root.ready && root.parts.reduce((sum, p) => sum + p.bytes, 0) > root.info.disk.used * 1.02
    /// The parts of the disk: [{ name, bytes, room }]. `bytes` is what was counted; the file system packs
    /// files, so together that can be more than what is used, and `room` is their share of that
    readonly property var parts: {
        if (!root.ready) return []
        const at = path => root.home[root.dir + path] || 0
        const games = at("/.local/share/Steam") + at("/.steam") + at("/Games")
        let seen = 0
        for (const path in root.home) {
            const name = path.slice(root.dir.length + 1)
            if (name !== "" && name.indexOf("/") < 0 && name[0] !== "." && name !== "Games") seen += root.home[path]
        }
        const all = [
            { name: "Games", bytes: games },
            { name: "Your files", bytes: seen },
            { name: "Data of apps", bytes: Math.max(0, at("") - games - seen) },
            { name: "Strix and its apps", bytes: root.store }
        ]
        const counted = all.reduce((sum, p) => sum + p.bytes, 0)
        const used = root.info.disk.used
        const share = counted > used ? used / counted : 1
        return all.map(p => ({ name: p.name, bytes: p.bytes, room: p.bytes * share }))
            .concat([{ name: "Everything else", bytes: Math.max(0, used - counted), room: Math.max(0, used - counted) }])
            .filter(p => p.bytes > used * 0.002)
    }
    /// The largest folders of the home, none inside another: [{ path, name, bytes }]
    readonly property var largest: {
        if (!root.home) return []
        const inner = ["/.local/share", "/.local/state", "/.cache", "/.config"]
        const out = []
        for (const path in root.home) {
            const name = path.slice(root.dir.length)
            const parent = name.slice(0, name.lastIndexOf("/"))
            // The folders apps keep their data in are looked into, the others are one thing
            if (name === "" || name === "/.local" || inner.indexOf(name) >= 0) continue
            if (parent !== "" && inner.indexOf(parent) < 0) continue
            if (root.home[path] > 1e9) out.push({ path: path, name: "~" + name, bytes: root.home[path] })
        }
        return out.sort((a, b) => b.bytes - a.bytes).slice(0, 5)
    }

    /// 1234567890 as "1.2 GB"
    function bytes(n) {
        if (!n) return "0 B"
        const units = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        while (n >= 1000 && i < units.length - 1) { n /= 1000; i += 1 }
        return (n < 10 && i > 0 ? n.toFixed(1) : Math.round(n)) + " " + units[i]
    }

    /// The disk could not be read: `info` stays null and nothing more comes
    property bool failed: false
    /// Asked for while it was still reading: once more after that
    property bool late: false
    function again() { if (show.running) root.late = true; else show.running = true }

    visible: false
    onActiveChanged: {
        if (active) look()
        else if (root.measuring) { root.cut = true; folders.running = false; system.running = false }
    }
    onMeasuringChanged: {
        if (root.measuring) return
        if (!root.cut) root.measured = Date.now()
        root.cut = false
        // Come back while the old one was still ending
        if (root.active) look()
    }
    Component.onCompleted: if (active) look()
    function look() {
        root.again()
        if (Date.now() - root.measured < 600000 || root.measuring) return
        folders.running = true
        system.running = true
    }

    Process {
        id: show
        command: ["strix-storage", "show"]
        stdout: StdioCollector { onStreamFinished: { try { root.info = JSON.parse(text) } catch (e) { root.info = null } root.failed = root.info === null } }
        onRunningChanged: if (!running && root.late) { root.late = false; running = true }
    }
    // One line for each disk that comes or goes
    Process {
        command: ["strix-storage", "watch"]
        running: root.active
        stdout: SplitParser { onRead: root.again() }
    }
    Process {
        id: folders
        command: ["nice", "-n", "19", "du", "-xb", "-d3", "--exclude=.snapshots", root.dir]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.cut) return
                const found = {}
                for (const line of text.split("\n")) {
                    const at = line.indexOf("\t")
                    if (at > 0) found[line.slice(at + 1)] = Number(line.slice(0, at))
                }
                root.home = found
            }
        }
    }
    Process {
        id: system
        command: ["nice", "-n", "19", "nix", "path-info", "--all", "--size", "--offline"]
        stdout: StdioCollector { onStreamFinished: if (!root.cut) root.store = text.split("\n").reduce((sum, line) => sum + (Number(line.split(/\s+/)[1]) || 0), 0) }
    }
}
