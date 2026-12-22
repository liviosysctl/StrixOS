// The theme repositories on Settings › Themes: themes from outside, in Git repositories laid out for
// Strix. They change the machine (strix-theme repos), so only an administrator (wheel) connects,
// updates or removes them; that runs in the terminal of Settings and the list is read again after.
import QtQuick
import Quickshell.Io
import Strix

SettingsGroup {
    id: root

    /// The scope of Settings and the page it stands on
    property var settings: null
    required property var page
    property bool active: false
    property bool admin: false
    readonly property var repos: root.settings ? root.settings.repos : []

    onActiveChanged: if (active) { read.running = true; groups.running = true }
    Component.onCompleted: if (active) { read.running = true; groups.running = true }

    function quoted(text) { return "'" + text.replace(/'/g, "'\\''") + "'" }
    function connect() {
        const at = address.text.trim()
        if (at === "") return
        root.settings.asRoot("sudo strix-theme repos add " + root.quoted(at) + " && sudo strix-rebuild switch", "Connecting " + at)
        address.text = ""
    }

    title: "Theme repositories"
    note: root.admin ? "Every update fetches their themes too. A change that fails the check is not taken." : "Only an administrator can change them."

    Process {
        id: read
        command: ["strix-theme", "repos", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = []
                try { list = JSON.parse(text) } catch (e) {}
                if (root.settings) root.settings.repos = list
            }
        }
    }
    Process {
        id: groups
        command: ["id", "-nG"]
        stdout: StdioCollector { onStreamFinished: root.admin = text.trim().split(/\s+/).indexOf("wheel") >= 0 }
    }
    Connections {
        target: root.settings
        function onRanAsRoot() { read.running = true }
    }

    Repeater {
        model: root.repos
        SettingsRow {
            id: repo
            required property var modelData
            readonly property string called: modelData.name || modelData.url
            iconName: "globe"
            title: repo.called
            text: modelData.problem || (modelData.themes || []).join(", ") + "\u2003" + modelData.url + "\u2003" + (modelData.rev || "-").slice(0, 7)
            problem: !!modelData.problem
            IconButton {
                id: again
                visible: root.admin
                enabled: !root.settings.busy
                iconName: "refresh-cw"
                Accessible.name: "Update " + repo.called
                onClicked: root.settings.asRoot("sudo strix-update --themes " + root.quoted(repo.called), "Updating " + repo.called)
                ToolTip { text: "Update now"; visible: again.hovered }
            }
            IconButton {
                id: drop
                visible: root.admin
                enabled: !root.settings.busy
                iconName: "trash-2"
                Accessible.name: "Remove " + repo.called
                onClicked: {
                    const url = repo.modelData.url
                    const called = repo.called
                    root.page.confirm({
                        title: "Remove " + called + "?",
                        text: "Its themes go away from this machine. You can connect it again later.",
                        accept: "Remove"
                    }, () => root.settings.asRoot("sudo strix-theme repos remove " + root.quoted(url) + " && sudo strix-rebuild switch", "Removing " + called))
                }
                ToolTip { text: "Remove"; visible: drop.hovered }
            }
            below: Switch {
                text: "Its themes take their turn on the desktop"
                checked: !!repo.modelData.cycle
                enabled: root.admin && !root.settings.busy
                onToggled: {
                    Sounds.switched(checked)
                    root.settings.asRoot("sudo strix-theme repos cycle " + root.quoted(repo.modelData.url) + (checked ? " on" : " off"), "Changing " + repo.called)
                }
            }
        }
    }
    SettingsRow {
        visible: root.admin
        row: "repositories"
        title: "Connect a repository"
        text: root.repos.length === 0 ? "None is connected yet" : ""
        TextField { id: address; width: 240; placeholderText: "owner/strix-theme-name"; onAccepted: root.connect() }
        Button { text: "Connect"; enabled: address.text.trim() !== "" && !root.settings.busy; onClicked: root.connect() }
    }
    SettingsRow {
        visible: !root.admin && root.repos.length === 0
        row: "repositories"
        title: "None connected"
    }
}
