// The open keys of Settings › Keys: yours, the SSH keys and the machine's, each with what can be
// done with it. SettingsKeys.qml holds the keys and speaks with strix-keys; this is how they are
// laid out, with the forms and the question before something is deleted.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Strix

Column {
    id: drawer

    /// The page (SettingsKeys.qml): the keys, the values shown and what can be done
    required property var keys

    /// The SSH form: "" closed, "new", or the key whose passphrase is to be kept
    property string sshForm: ""
    property string sshError: ""
    property bool sshBusy: false

    spacing: Theme.space6

    function addKey(place) {
        drawer.keys.formError = ""
        drawer.keys.form = { drawer: place, name: "", note: "", host: "" }
    }
    function edit(place, key) {
        drawer.keys.formError = ""
        drawer.keys.form = { drawer: place, name: key.name, note: key.note || "", host: key.nix || "" }
    }
    function confirm(place, name) {
        question.place = place
        question.name = name
        question.open()
    }
    function openSsh(what) {
        drawer.sshError = ""
        drawer.sshForm = what
        sshField.text = ""
        Qt.callLater(() => sshField.field.forceActiveFocus())
    }
    function runSsh() {
        const keep = drawer.sshForm !== "new"
        const name = keep ? drawer.sshForm : sshField.text.trim()
        drawer.sshBusy = true
        drawer.keys.run(["strix-keys", "ssh", keep ? "keep" : "new", name], keep ? sshField.text : "", (code, out, err) => {
            drawer.sshBusy = false
            if (code !== 0) { drawer.sshError = err; return }
            drawer.sshForm = ""
            drawer.keys.refresh()
        })
    }

    SettingsGroup {
        title: "Yours"
        note: "In your keyring, which opens with your login."
        aside: Button {
            visible: !yours.visible
            text: "Add a key"
            onClicked: drawer.addKey("yours")
        }
        KeysForm {
            id: yours
            readonly property var open: drawer.keys.form
            visible: open !== null && open.drawer === "yours"
            place: "yours"
            name: visible ? open.name : ""
            note: visible ? open.note : ""
            error: drawer.keys.formError
            busy: drawer.keys.saving
            onSave: (name, value, note, host) => drawer.keys.save("yours", name, value, note, "")
            onCancel: drawer.keys.form = null
        }
        Repeater {
            model: drawer.keys.mine
            KeysEntry {
                id: mine
                required property var modelData
                key: mine.modelData
                value: drawer.keys.shown["yours/" + mine.modelData.name] || ""
                onShow: drawer.keys.toggle("yours", mine.modelData.name)
                onCopy: drawer.keys.copy("yours", mine.modelData.name, mine)
                onChange: drawer.edit("yours", mine.modelData)
                onRemove: drawer.confirm("yours", mine.modelData.name)
            }
        }
        SettingsEmpty { visible: drawer.keys.mine.length === 0 && !yours.visible; title: "No keys yet" }
    }

    SettingsGroup {
        title: "SSH keys"
        note: "In ~/.ssh. The keyring keeps their passphrases and the agent gets them after the login, so you never type them."
        aside: Button {
            visible: drawer.sshForm === ""
            text: "Make a key"
            onClicked: drawer.openSsh("new")
        }
        Column {
            visible: drawer.sshForm !== ""
            width: Math.min(parent.width, 400)
            spacing: Theme.space2
            topPadding: Theme.space3
            bottomPadding: Theme.space4
            TextField {
                id: sshField
                width: parent.width
                label: drawer.sshForm === "new" ? "Name" : "Passphrase of " + drawer.sshForm
                help: drawer.sshForm === "new" ? "The file in ~/.ssh. Its passphrase is made for you and kept in the keyring." : ""
                placeholderText: drawer.sshForm === "new" ? "id_ed25519" : ""
                echoMode: drawer.sshForm === "new" ? TextInput.Normal : TextInput.Password
                onAccepted: if (sshField.text !== "") drawer.runSsh()
            }
            Label {
                visible: drawer.sshError !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                textStyle: "caption"
                color: Theme.error
                text: drawer.sshError
            }
            Row {
                spacing: Theme.space2
                Button {
                    text: drawer.sshForm === "new" ? "Make" : "Keep"
                    variant: "primary"
                    loading: drawer.sshBusy
                    enabled: sshField.text !== "" && !drawer.sshBusy
                    onClicked: drawer.runSsh()
                }
                Button { text: "Cancel"; variant: "quiet"; onClicked: drawer.sshForm = "" }
            }
        }
        Repeater {
            model: drawer.keys.ssh
            SettingsRow {
                id: pair
                required property var modelData
                title: pair.modelData.name
                text: pair.modelData.kept ? "Opens at the login: the keyring keeps its passphrase"
                    : pair.modelData.encrypted ? "Asks for its passphrase on first use"
                    : "Has no passphrase"
                Button {
                    text: copiedKey.running ? "Copied" : "Copy"
                    onClicked: { Quickshell.execDetached(["wl-copy", pair.modelData.public]); copiedKey.restart() }
                }
                Button {
                    visible: pair.modelData.encrypted && !pair.modelData.kept
                    text: "Keep passphrase"
                    onClicked: drawer.openSsh(pair.modelData.name)
                }
                IconButton {
                    id: drop
                    iconName: "trash-2"
                    danger: true
                    Accessible.name: "Delete " + pair.modelData.name
                    onClicked: drawer.confirm("ssh", pair.modelData.name)
                    ToolTip { text: "Delete"; visible: drop.hovered }
                }
                Timer { id: copiedKey; interval: 1600 }
            }
        }
        SettingsEmpty { visible: drawer.keys.ssh.length === 0 && drawer.sshForm === ""; title: "None in ~/.ssh" }
    }

    SettingsGroup {
        title: "This machine"
        note: "Only root can read them, each encrypted for this machine. A key with a host goes to Nix as a token for it, for a private repository in the configuration."
        aside: Button {
            visible: !theirs.visible
            text: "Add a key"
            onClicked: drawer.addKey("machine")
        }
        KeysForm {
            id: theirs
            readonly property var open: drawer.keys.form
            visible: open !== null && open.drawer === "machine"
            place: "machine"
            name: visible ? open.name : ""
            note: visible ? open.note : ""
            host: visible ? open.host : ""
            error: drawer.keys.formError
            busy: drawer.keys.saving
            onSave: (name, value, note, host) => drawer.keys.save("machine", name, value, note, host)
            onCancel: drawer.keys.form = null
        }
        Repeater {
            model: drawer.keys.machine
            KeysEntry {
                id: kept
                required property var modelData
                key: kept.modelData
                value: drawer.keys.shown["machine/" + kept.modelData.name] || ""
                onShow: drawer.keys.toggle("machine", kept.modelData.name)
                onCopy: drawer.keys.copy("machine", kept.modelData.name, kept)
                onChange: drawer.edit("machine", kept.modelData)
                onRemove: drawer.confirm("machine", kept.modelData.name)
            }
        }
        SettingsEmpty { visible: drawer.keys.machine.length === 0 && !theirs.visible; title: "No keys yet" }
    }

    Dialog {
        id: question
        property string place: ""
        property string name: ""
        title: "Delete " + name + "?"
        text: question.place === "ssh" ? "The key and its passphrase are gone for good. Servers that know only this key no longer let you in."
            : question.place === "machine" ? "The key is gone for good, and Nix no longer gets it."
            : "The key is gone for good. Apps that ask for it get nothing."
        acceptText: "Delete"
        danger: true
        onAccepted: drawer.keys.remove(question.place, question.name)
    }
}
