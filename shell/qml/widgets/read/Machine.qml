// This machine: the version of the system, its kernel, how long it has been up, whether an update is
// ready (update.json of strix-update-check), whether a new kernel waits for a restart, and how the
// backup went (status.json of strix-backup).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Reader {
    id: root

    property string name: "Strix"
    property string version: ""
    /// "2026-12-09", the day the packages are from
    property string built: ""
    property string kernel: ""
    property int generation: 0
    property bool restart: false
    /// Seconds since the start
    property real uptime: 0
    property bool update: false
    property var changes: []
    /// { at: a date or null, ok }, or null where no backup is set up
    property var backup: null

    function look() { links.running = true; osrelease.reload(); kernelFile.reload(); updateFile.reload(); backupFile.reload(); up.reload() }
    onOnChanged: if (on) root.look()
    Timer { interval: 60000; running: root.on; repeat: true; onTriggered: { up.reload(); updateFile.reload() } }
    // After a rebuild in a terminal: seen within the quarter of an hour
    Timer { interval: 900000; running: root.on; repeat: true; onTriggered: root.look() }

    // The generation is where a link points, and a restart waits when the running kernel is not the
    // installed one: one look at the links
    Process {
        id: links
        command: ["sh", "-c", "readlink /nix/var/nix/profiles/system; readlink -f /run/booted-system/kernel; readlink -f /run/current-system/kernel"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n")
                const m = /system-(\d+)-link/.exec(l[0] || "")
                root.generation = m ? Number(m[1]) : 0
                root.restart = l.length === 3 && l[1] !== l[2]
            }
        }
    }
    FileView {
        id: osrelease
        path: "/etc/os-release"
        printErrors: false
        onLoaded: {
            const get = key => ((new RegExp("^" + key + "=\"?([^\"\\n]*)\"?$", "m")).exec(text()) || [])[1] || ""
            root.name = get("NAME") || "Strix"
            root.version = get("IMAGE_VERSION") || get("VERSION_ID")
            const day = /\.(\d{4})(\d\d)(\d\d)\./.exec(get("BUILD_ID"))
            root.built = day ? day[1] + "-" + day[2] + "-" + day[3] : ""
        }
    }
    FileView { id: kernelFile; path: "/proc/sys/kernel/osrelease"; printErrors: false; onLoaded: root.kernel = text().trim() }
    FileView { id: up; path: "/proc/uptime"; printErrors: false; onLoaded: root.uptime = parseFloat(text()) || 0 }
    FileView {
        id: updateFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/update.json"
        printErrors: false
        onLoaded: {
            let u = null
            try { u = JSON.parse(text()) } catch (e) {}
            root.update = !!(u && u.available)
            root.changes = (u && u.changes) || []
        }
        onLoadFailed: { root.update = false; root.changes = [] }
    }
    FileView {
        id: backupFile
        path: "/var/lib/strix/backup/status.json"
        printErrors: false
        onLoaded: { try { root.backup = root.backupOf(JSON.parse(text())) } catch (e) { root.backup = null } }
        onLoadFailed: root.backup = null
    }
    function backupOf(s) { return !s.state || s.state === "off" ? null : { at: s.last && s.last.at ? new Date(s.last.at * 1000) : null, ok: s.state !== "failed" } }
}
