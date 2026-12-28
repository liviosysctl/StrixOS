// What the first page of Settings tells about this machine: its name, processor, memory and disk, how
// long it runs, and what needs a look (an update, a backup that failed, a disk that is nearly full).
// Read when the page comes up, and the memory now and then while it is there.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    property bool active: false
    property string host: ""
    property string processor: ""
    property string memory: ""
    property real memoryShare: -1
    property string disk: ""
    property real diskShare: -1
    /// Every disk, that of the system first: { path, name, size, used }
    property var disks: []
    property string running: ""
    property var update: null
    property var backup: null

    readonly property var notes: {
        const out = []
        if (root.update && root.update.available) {
            const n = (root.update.changes || []).length
            out.push({ icon: "download", title: "An update is ready", text: n > 0 ? n + (n === 1 ? " change" : " changes") : "", page: "versions", row: "update" })
        }
        if (root.backup && root.backup.state === "failed")
            out.push({ icon: "circle-alert", title: "The last backup failed", text: root.backup.message || "", page: "backup", row: "" })
        if (root.backup && (root.backup.state || "off") === "off")
            out.push({ icon: "cloud", title: "No backup yet", text: "If this disk breaks, your files are gone with it", page: "backup", row: "" })
        for (const d of root.disks) {
            const own = d.path === "/"
            if (d.used / d.size > 0.9)
                out.push({ icon: "hard-drive", title: (!own ? d.name : root.disks.length > 1 ? "The system disk" : "The disk") + " is nearly full", text: root.filled(d), page: "storage", row: own ? "disk" : "disk:" + d.path })
        }
        return out
    }

    function size(bytes) {
        const gb = bytes / 1e9
        return gb >= 1000 ? (gb / 1000).toFixed(1) + " TB" : gb >= 10 ? Math.round(gb) + " GB" : gb.toFixed(1) + " GB"
    }
    function filled(disk) { return root.size(disk.used) + " of " + root.size(disk.size) + " used" }
    function field(text, name) { return Number((new RegExp("^" + name + ":\\s+(\\d+)", "m").exec(text) || [0, 0])[1]) * 1024 }

    visible: false
    onActiveChanged: if (active) again()
    Component.onCompleted: if (active) again()
    function again() {
        root.look()
        storage.running = true
        updates.reload()
    }
    function look() { memoryFile.reload(); uptimeFile.reload() }
    Timer { interval: 5000; repeat: true; running: root.active; onTriggered: root.look() }

    FileView { path: "/etc/hostname"; printErrors: false; onLoaded: root.host = text().trim() }
    FileView {
        path: "/proc/cpuinfo"
        printErrors: false
        onLoaded: {
            const name = /^model name\s*:\s*(.*)$/m.exec(text())
            root.processor = name ? name[1].replace(/\((R|TM)\)/g, "").replace(/\s+(CPU\s*)?@.*$/, "").replace(/\s+\d+-Core Processor/, "").replace(/\s+/g, " ").trim() : ""
        }
    }
    FileView {
        id: memoryFile
        path: "/proc/meminfo"
        printErrors: false
        onLoaded: {
            const total = root.field(text(), "MemTotal")
            const used = total - root.field(text(), "MemAvailable")
            if (total <= 0) return
            root.memory = root.size(used) + " of " + root.size(total) + " used"
            root.memoryShare = used / total
        }
    }
    FileView {
        id: uptimeFile
        path: "/proc/uptime"
        printErrors: false
        onLoaded: {
            const minutes = Math.floor(Number(text().split(" ")[0]) / 60)
            const hours = Math.floor(minutes / 60)
            const days = Math.floor(hours / 24)
            root.running = days > 0 ? days + (days === 1 ? " day" : " days") : hours > 0 ? hours + " h " + minutes % 60 + " min" : minutes + " min"
        }
    }
    Process {
        id: storage
        command: ["strix-storage", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                let info = null
                try { info = JSON.parse(text) } catch (e) { return }
                root.disk = root.filled(info.disk)
                root.diskShare = info.disk.used / info.disk.size
                root.disks = info.disks
            }
        }
    }
    FileView {
        id: updates
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/update.json"
        printErrors: false
        onLoaded: { try { root.update = JSON.parse(text()) } catch (e) { root.update = null } }
        onLoadFailed: root.update = null
    }
    FileView {
        path: "/var/lib/strix/backup/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.backup = JSON.parse(text()) } catch (e) { root.backup = null } }
    }
}
