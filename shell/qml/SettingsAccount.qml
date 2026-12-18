// Settings › Account: the login of this person. The password changes in a terminal with passwd,
// which asks for the old one first and changes the keyring with it. The name and email of Git
// are the global ones (git config --global). SSH keys are on the page Keys (SettingsKeys.qml).
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property bool active: false
    property bool admin: false
    property string gitName: ""
    property string gitEmail: ""
    property string saved: ""

    /// A command for the terminal of Settings
    signal run(string script)
    /// The page Keys, where the SSH keys are
    signal keys()

    readonly property string user: Quickshell.env("USER") || ""

    function refresh() {
        groups.running = true
        readName.running = true
        readEmail.running = true
    }
    onActiveChanged: if (active) refresh()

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

    SettingGroup {
        title: "Sign-in"
        SettingRow {
            width: parent.width
            title: page.user
            text: page.admin ? "Administrator: may change the machine with your password" : "May not change the machine"
        }
        SettingRow {
            width: parent.width
            title: "Password"
            text: "The password of the login, the lock screen and the keyring; the old one is asked first"
            Button { text: "Change"; onClicked: page.run("passwd") }
        }
    }

    SettingGroup {
        title: "Git"
        Label {
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "caption"
            color: Theme.textMuted
            text: "The name and the email every commit of yours carries."
        }
        SettingRow {
            width: parent.width
            title: "Name"
            TextField {
                id: name
                width: 240
                placeholderText: "Your full name"
                onAccepted: save.clicked()
            }
        }
        SettingRow {
            width: parent.width
            title: "Email"
            TextField {
                id: email
                width: 240
                placeholderText: "you@example.org"
                onAccepted: save.clicked()
            }
        }
        Item {
            width: parent.width
            height: save.height
            Button {
                id: save
                anchors.right: parent.right
                text: page.saved !== "" ? page.saved : "Save"
                variant: "primary"
                enabled: name.text.trim() !== page.gitName || email.text.trim() !== page.gitEmail
                onClicked: {
                    if (name.text.trim() !== "") Quickshell.execDetached(["git", "config", "--global", "user.name", name.text.trim()])
                    if (email.text.trim() !== "") Quickshell.execDetached(["git", "config", "--global", "user.email", email.text.trim()])
                    page.gitName = name.text.trim()
                    page.gitEmail = email.text.trim()
                    page.saved = "Saved"
                    savedTimer.restart()
                }
            }
            Timer { id: savedTimer; interval: 1600; onTriggered: page.saved = "" }
        }
    }

    SettingGroup {
        title: "SSH keys"
        SettingRow {
            width: parent.width
            last: true
            title: "SSH keys"
            text: "Made and kept on the page Keys, with their passphrases in the keyring"
            Button { text: "Open Keys"; onClicked: page.keys() }
        }
    }
}
