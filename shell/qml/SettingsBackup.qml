// Settings › Backup: where the backups go and how the last one went, from the status strix-backup
// writes (/var/lib/strix/backup/status.json, watched), a backup now, files brought back, setting up
// and stopping. Backing up now starts strix-backup.service, which the main user may (polkit); setting
// up, bringing back and stopping ask in the terminal of Settings with sudo.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property var report: ({})
    readonly property string state: page.report.state || "off"
    readonly property bool on: page.state !== "off"
    readonly property var last: page.report.last || null

    status: !page.on ? "Not set up" : page.state === "running" ? "Backing up"
        : page.last ? (page.state === "failed" ? "Last good one " : "Last one ") + page.when(page.last.at) : "None made yet"

    FileView {
        path: "/var/lib/strix/backup/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { page.report = JSON.parse(text()) } catch (e) { page.report = {} } }
        onLoadFailed: page.report = {}
    }

    function when(seconds) {
        const at = new Date(seconds * 1000)
        return new Date().toDateString() === at.toDateString() ? "today at " + Qt.formatTime(at, "HH:mm") : "on " + Qt.formatDateTime(at, "d MMMM 'at' HH:mm")
    }
    /// 1234567 as "1.2 MB"
    function size(bytes) {
        const units = ["bytes", "KB", "MB", "GB", "TB"]
        let value = bytes || 0
        let unit = 0
        while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++ }
        return unit === 0 ? value + " bytes" : value.toFixed(1) + " " + units[unit]
    }

    /// The last backup that went well, in numbers
    readonly property string told: page.last ? page.size(page.last.added) + " new, " + (page.report.snapshots || 0) + " backups kept" : ""

    SettingsGroup {
        visible: !page.on
        note: "Setting up runs in a terminal and asks for your password."
        SettingsEmpty {
            standsFor: ["setup", "backup-now", "restore"]
            iconName: "cloud"
            title: "If this disk breaks, your files are gone with it"
            text: "A backup copies your home and the machine's own data to another place, once a day: a server over SSH, Proton Drive, a disk or any restic repository."
            action: page.busy ? "" : "Set up a backup"
            primary: true
            onTriggered: page.asRoot("sudo strix-backup setup", "Setting up the backup")
        }
    }

    SettingsGroup {
        visible: page.on
        note: "Runs once a day while the machine is on power."
        SettingsRow {
            row: "backup-now"
            iconName: page.state === "failed" ? "circle-alert" : page.state === "running" ? "arrow-up" : page.last ? "circle-check" : "clock"
            title: page.state === "running" ? "Backing up" : page.state === "failed" ? "The last try failed" : page.state === "waiting" ? "Waiting" : page.last ? "Backed up " + page.when(page.last.at) : "No backup made yet"
            text: page.state === "running" ? "Goes on when Settings is closed"
                : (page.report.message || "") !== "" ? page.report.message
                : page.told
            problem: page.state === "failed"
            Button {
                text: "Back up now"
                loading: page.state === "running"
                enabled: page.state !== "running"
                onClicked: Quickshell.execDetached(["systemctl", "start", "--no-block", "strix-backup.service"])
            }
        }
        // A try that failed or has not begun says so above; what there is stays in sight
        SettingsRow {
            visible: page.last !== null && (page.report.message || "") !== ""
            iconName: "circle-check"
            title: "Backed up " + (page.last ? page.when(page.last.at) : "")
            text: page.told
        }
        SettingsRow {
            row: "setup"
            iconName: "server"
            title: "Goes to"
            text: page.report.where || "The repository"
            Button { text: "Change"; enabled: !page.busy; onClicked: page.asRoot("sudo strix-backup setup", "Changing the backup") }
        }
        SettingsRow {
            row: "restore"
            iconName: "undo-2"
            title: "Bring files back"
            text: "From any backup, into the folder Restored in your home"
            Button { text: "Restore"; enabled: !page.busy; onClicked: page.asRoot("sudo strix-backup restore", "Bringing files back") }
        }
    }

    SettingsGroup {
        visible: page.on
        SettingsRow {
            title: "Stop the backups"
            text: "The ones already made stay where they are"
            Button {
                variant: "danger"
                text: "Stop"
                enabled: !page.busy
                onClicked: page.confirm({
                    title: "Stop the backups?",
                    text: "New files are no longer copied. The backups already made and their key stay.",
                    accept: "Stop"
                }, () => page.asRoot("sudo strix-backup off", "Stopping the backups"))
            }
        }
    }
}
