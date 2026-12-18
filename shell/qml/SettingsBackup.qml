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

    property bool active: false
    /// A command for the terminal of Settings, which asks for the password
    signal run(string script)

    property var status: ({})
    readonly property string state: page.status.state || "off"
    readonly property var last: page.status.last || null

    FileView {
        path: "/var/lib/strix/backup/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { page.status = JSON.parse(text()) } catch (e) { page.status = {} }
        }
        onLoadFailed: page.status = {}
    }

    function when(seconds) {
        return Qt.formatDateTime(new Date(seconds * 1000), "d MMM yyyy, HH:mm")
    }
    /// 1234567 as "1.2 MB"
    function size(bytes) {
        const units = ["bytes", "kB", "MB", "GB", "TB"]
        let value = bytes || 0
        let unit = 0
        while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++ }
        return unit === 0 ? value + " bytes" : value.toFixed(1) + " " + units[unit]
    }

    SettingGroup {
        title: "Copies"
        Label {
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "body"
            color: Theme.textMuted
            text: "Your home folder and what the machine keeps, copied to a place away from it about once a day "
                + "while it is on power. Should this disk break, everything comes back from there."
        }
        SettingRow {
            width: parent.width
            title: page.state === "off" ? "Not set up" : "Backups go to " + (page.status.where || "the repository")
            text: page.state === "off" ? "A server of your homelab over SSH, Proton Drive, a disk, or any restic repository" : ""
            Button {
                variant: page.state === "off" ? "primary" : "default"
                text: page.state === "off" ? "Set up" : "Change"
                onClicked: page.run("sudo strix-backup setup")
            }
        }
        SettingRow {
            visible: page.state !== "off"
            width: parent.width
            title: page.state === "running" ? "Backing up" : "Last backup"
            text: page.state === "running" ? "Runs in the background, also when Settings is closed"
                : page.last ? page.when(page.last.at) + ", " + page.size(page.last.added) + " new, "
                    + (page.status.snapshots || 0) + " kept"
                : "None yet"
            Button {
                text: "Back up now"
                loading: page.state === "running"
                enabled: page.state !== "running"
                onClicked: Quickshell.execDetached(["systemctl", "start", "--no-block", "strix-backup.service"])
            }
        }
    }

    // Only with a backup set up: before, there is nothing to bring back
    SettingGroup {
        title: "Bringing back"
        visible: page.state !== "off"
        SettingRow {
            visible: (page.state === "failed" || page.state === "waiting" || page.state === "ok") && (page.status.message || "") !== ""
            width: parent.width
            title: page.state === "failed" ? "The last try failed" : page.state === "waiting" ? "Waiting" : "Note"
            text: page.status.message || ""
        }
        SettingRow {
            visible: page.state !== "off"
            width: parent.width
            title: "Bring files back"
            text: "A file or a folder from any backup, into Restored in your home folder"
            Button { text: "Restore"; onClicked: page.run("sudo strix-backup restore") }
        }
        SettingRow {
            visible: page.state !== "off"
            width: parent.width
            last: true
            title: "Stop the backups"
            text: "The ones already made stay where they are, and so does their key"
            Button { variant: "quiet"; text: "Stop"; onClicked: page.run("sudo strix-backup off") }
        }
    }
}
