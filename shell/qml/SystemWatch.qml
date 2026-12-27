// Says once what the system did on its own: a new version that did not start, so the one before it
// starts again (boot-menu, /var/lib/strix/boot/went-back.json), and a backup that failed or has not
// worked for a week (strix-backup, /var/lib/strix/backup/status.json). What was said is kept in
// ~/.local/state/strix/said.json, so a restart of the shell says nothing twice.
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    /// What was said already: the time of each record
    property var said: ({})
    property bool ready: false
    readonly property int week: 7 * 24 * 3600

    function now() { return Math.floor(Date.now() / 1000) }

    function remember(key, value) {
        const next = Object.assign({}, root.said)
        next[key] = value
        root.said = next
        Quickshell.execDetached(["mkdir", "-p", Quickshell.env("HOME") + "/.local/state/strix"])
        memory.setText(JSON.stringify(next) + "\n")
    }

    /// `sign` is what its owl turns into (Notifs)
    function tell(sign, urgent, title, body) {
        Quickshell.execDetached(["notify-send", "--app-name=System", "--icon=strix-" + sign, urgent ? "--urgency=critical" : "--urgency=normal", title, body])
    }

    FileView {
        id: memory
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/said.json"
        printErrors: false
        onLoaded: {
            try { root.said = JSON.parse(text()) } catch (e) { root.said = {} }
            root.ready = true
            wentBack.reload()
            backup.reload()
        }
        onLoadFailed: {
            root.ready = true
            wentBack.reload()
            backup.reload()
        }
    }

    FileView {
        id: wentBack
        path: "/var/lib/strix/boot/went-back.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (!root.ready) return
            let record = null
            try { record = JSON.parse(text()) } catch (e) { return }
            if (!record.at || record.at === root.said.wentBack || root.now() - record.at > root.week) return
            root.remember("wentBack", record.at)
            root.tell("update", true, "The new version did not start",
                record.failed + " did not come up twice, so " + record.kept
                + " started instead and stays until an update brings a fixed one.")
        }
    }

    FileView {
        id: backup
        path: "/var/lib/strix/backup/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            if (!root.ready) return
            let status = null
            try { status = JSON.parse(text()) } catch (e) { return }
            if (status.state === "failed" && status.at !== root.said.backupFailed) {
                root.remember("backupFailed", status.at)
                root.tell("backup", false, "The backup failed", status.message || "Settings › Backup says more.")
                return
            }
            // A week without a backup that worked, said once a week
            const last = status.last ? status.last.at : 0
            if (status.state !== "off" && last > 0 && root.now() - last > root.week
                && root.now() - (root.said.backupOld || 0) > root.week) {
                root.remember("backupOld", root.now())
                root.tell("backup", false, "No backup for a week", status.message || "Settings › Backup makes one now.")
            }
        }
    }
}
