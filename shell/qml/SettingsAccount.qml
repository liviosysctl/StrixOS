// Settings › Account: the login of this person. The password changes in a terminal with passwd,
// which asks for the old one first and changes the keyring with it. The name and email of Git are the
// global ones (git config --global). SSH keys are on the page Keys.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    readonly property string user: Quickshell.env("USER") || ""
    property bool admin: false
    property string gitName: ""
    property string gitEmail: ""
    readonly property bool changed: name.text.trim() !== page.gitName || email.text.trim() !== page.gitEmail

    status: page.user + (page.admin ? ", administrator" : "")

    onActiveChanged: {
        if (!active) return
        groups.running = true
        readName.running = true
        readEmail.running = true
    }

    Process {
        id: groups
        command: ["id", "-nG"]
        stdout: StdioCollector { onStreamFinished: page.admin = text.trim().split(/\s+/).indexOf("wheel") >= 0 }
    }
    Process {
        id: readName
        command: ["git", "config", "--global", "user.name"]
        stdout: StdioCollector { onStreamFinished: { page.gitName = text.trim(); name.text = page.gitName } }
    }
    Process {
        id: readEmail
        command: ["git", "config", "--global", "user.email"]
        stdout: StdioCollector { onStreamFinished: { page.gitEmail = text.trim(); email.text = page.gitEmail } }
    }

    /// Why Git did not take it
    property string error: ""
    function save() {
        if (!page.changed || write.running) return
        const put = (key, value, was) => value === was ? [] : [value === "" ? ["--unset-all", key] : ["--replace-all", key, value]]
        write.left = put("user.name", name.text.trim(), page.gitName).concat(put("user.email", email.text.trim(), page.gitEmail))
        page.error = ""
        write.next()
    }
    // One after the other: two at once would fight over the lock of the file
    Process {
        id: write
        property var left: []
        function next() {
            command = ["git", "config", "--global"].concat(left[0])
            left = left.slice(1)
            running = true
        }
        stderr: StdioCollector { id: refused }
        onExited: code => Qt.callLater(() => {
            if (code !== 0) { page.error = refused.text.trim() || "Git did not take it."; return }
            if (write.left.length > 0) { write.next(); return }
            page.gitName = name.text.trim()
            page.gitEmail = email.text.trim()
            saved.restart()
        })
    }

    SettingsGroup {
        SettingsRow {
            row: "password"
            title: "Password"
            text: "For the login, the lock screen and your keyring. The old one is asked first."
            Button { text: "Change"; enabled: !page.busy; onClicked: page.asRoot("passwd", "Changing the password") }
        }
        SettingsRow {
            title: "Rights"
            text: page.admin ? "May change this machine, with the password" : "May not change this machine"
        }
    }

    SettingsGroup {
        title: "Git"
        note: "Every commit of yours carries them."
        SettingsRow {
            row: "git"
            title: "Name"
            TextField {
                id: name
                width: 280
                placeholderText: "Your full name"
                onAccepted: page.save()
                Keys.onEscapePressed: event => { text = page.gitName; event.accepted = false }
            }
        }
        SettingsRow {
            title: "Email"
            TextField {
                id: email
                width: 280
                placeholderText: "you@example.org"
                onAccepted: page.save()
                Keys.onEscapePressed: event => { text = page.gitEmail; event.accepted = false }
            }
        }
        // Only while there is something to keep
        SettingsRow {
            visible: page.changed || saved.running
            title: page.changed ? "Not saved yet" : "Saved"
            text: page.changed ? page.error : ""
            problem: page.changed && page.error !== ""
            Button {
                visible: page.changed
                text: "Save"
                variant: "primary"
                onClicked: page.save()
            }
            Timer { id: saved; interval: 1600 }
        }
    }

    SettingsGroup {
        SettingsRow {
            iconName: "lock"
            title: "SSH keys and tokens"
            text: "On the page Keys"
            link: true
            onPressed: page.settings.go("keys", "ssh-key")
        }
    }
}
