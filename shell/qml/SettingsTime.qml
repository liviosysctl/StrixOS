// Settings › Date and time: the clock, whether it follows the internet, and the time zone (timedated;
// both ask for the password of an administrator). On a machine whose machine.nix still names the time
// zone (installed before 0.7) NixOS keeps it fixed: one step in a terminal hands it over, it removes
// the line and rebuilds.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property string zone: ""
    property bool synced: false
    property bool ntp: false
    property var zones: []
    property string error: ""
    /// machine.nix names the time zone: NixOS does not let it be changed
    property bool fixed: false

    status: page.zone !== "" ? page.city(page.zone) + ", " + page.region(page.zone) : ""

    function city(zone) { return zone.split("/").pop().replace(/_/g, " ") }
    function region(zone) { return zone.split("/").slice(0, -1).join(", ").replace(/_/g, " ") }
    function find(text) {
        const t = text.toLowerCase().replace(/ /g, "_")
        return t === "" ? [] : page.zones.filter(z => z.toLowerCase().indexOf(t) >= 0)
            .sort((a, b) => page.city(b).toLowerCase().startsWith(text.toLowerCase()) - page.city(a).toLowerCase().startsWith(text.toLowerCase()))
            .slice(0, 6).map(z => ({ text: page.city(z), detail: page.region(z), value: z }))
    }

    onActiveChanged: if (active) {
        status_.running = true
        machine.reload()
        if (page.zones.length === 0) list.running = true
    }

    SystemClock { id: clock; precision: SystemClock.Minutes; enabled: page.active }
    Process {
        id: status_
        command: ["timedatectl", "show", "--property=Timezone", "--property=NTP", "--property=NTPSynchronized"]
        stdout: StdioCollector {
            onStreamFinished: {
                const get = key => ((new RegExp("^" + key + "=(.*)$", "m")).exec(text) || [])[1] || ""
                page.zone = get("Timezone")
                page.ntp = get("NTP") === "yes"
                page.synced = get("NTPSynchronized") === "yes"
            }
        }
    }
    Process {
        id: list
        command: ["timedatectl", "list-timezones", "--no-pager"]
        stdout: StdioCollector { onStreamFinished: page.zones = text.split("\n").filter(z => z !== "") }
    }
    FileView {
        id: machine
        path: "/etc/nixos/machine.nix"
        printErrors: false
        onLoaded: page.fixed = /^\s*time\.timeZone\s*=/m.test(text())
    }
    Process {
        id: change
        stderr: StdioCollector { onStreamFinished: if (text.trim() !== "") page.error = text.trim() }
        onExited: code => { if (code === 0) page.error = ""; status_.running = true }
    }
    function run(words) {
        page.error = ""
        change.command = ["timedatectl"].concat(words)
        change.running = true
    }

    SettingsGroup {
        Item {
            width: parent.width
            height: face.height + 2 * Theme.space5
            Column {
                id: face
                anchors.centerIn: parent
                spacing: Theme.space2
                Label { anchors.horizontalCenter: parent.horizontalCenter; textStyle: "display"; text: Qt.formatTime(clock.date, "HH:mm") }
                Label { anchors.horizontalCenter: parent.horizontalCenter; color: Theme.textMuted; text: Qt.formatDate(clock.date, "dddd, d MMMM yyyy") }
            }
        }
    }

    SettingsGroup {
        SettingsSwitch {
            row: "internet-time"
            title: "Time from the internet"
            text: !page.ntp ? "The clock runs by itself" : page.synced ? "Right to the second" : "Waiting for the network"
            checked: page.ntp
            onToggled: on => page.run(["set-ntp", on ? "true" : "false"])
        }
        SettingsRow {
            visible: !page.fixed
            row: "timezone"
            title: "Time zone"
            text: page.zone !== "" ? page.zone.replace(/_/g, " ") : "Not known"
            SettingsFinder {
                id: finder
                width: 280
                placeholderText: "Find a city"
                current: page.zone
                results: page.find(text.trim())
                none: "No city by that name. Try a larger one in the same zone."
                onTaken: entry => { page.run(["set-timezone", entry.value]); clear() }
            }
        }
        // Installed before Settings could change it: machine.nix holds it
        SettingsRow {
            visible: page.fixed
            row: "timezone"
            title: "Time zone"
            text: "Written in /etc/nixos/machine.nix. Take the line out once, and it can be changed here."
            Button {
                text: "Take it out"
                enabled: !!page.settings && !page.settings.busy
                onClicked: page.asRoot("sudo sed -i '/^[[:space:]]*time\\.timeZone[[:space:]]*=/d' /etc/nixos/machine.nix && sudo strix-rebuild switch && sudo timedatectl set-timezone " + page.zone, "Taking the time zone out of machine.nix")
            }
        }
        SettingsRow {
            visible: page.error !== ""
            iconName: "circle-alert"
            title: "Not changed"
            text: page.error
            problem: true
        }
    }
}
