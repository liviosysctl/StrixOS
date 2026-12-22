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

    spacing: Theme.space2

    component Heading: Column {
        id: heading
        property string title
        property string text
        width: drawer.width
        topPadding: Theme.space4
        spacing: Theme.space1
        Label { textStyle: "subtitle"; color: Theme.text; text: heading.title }
        Label { width: heading.width; wrapMode: Text.WordWrap; textStyle: "caption"; color: Theme.textMuted; text: heading.text }
    }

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

    // ------------------------------------------------ Yours
    Heading { title: "Yours"; text: "In your keyring, which opens with your login." }
    Repeater {
        model: drawer.keys.mine
        KeysEntry {
            id: mine
            required property var modelData
            required property int index
            width: drawer.width
            key: mine.modelData
            value: drawer.keys.shown["yours/" + mine.modelData.name] || ""
            last: mine.index === drawer.keys.mine.length - 1
            onShow: drawer.keys.toggle("yours", mine.modelData.name)
            onCopy: drawer.keys.copy("yours", mine.modelData.name, mine)
            onChange: drawer.edit("yours", mine.modelData)
            onRemove: drawer.confirm("yours", mine.modelData.name)
        }
    }
    Label {
        visible: drawer.keys.mine.length === 0
        textStyle: "caption"
        color: Theme.textFaint
        text: "No keys yet"
    }
    KeysForm {
        readonly property var open: drawer.keys.form
        visible: open !== null && open.drawer === "yours"
        width: drawer.width
        place: "yours"
        name: visible ? open.name : ""
        note: visible ? open.note : ""
        error: drawer.keys.formError
        busy: drawer.keys.saving
        onSave: (name, value, note, host) => drawer.keys.save("yours", name, value, note, "")
        onCancel: drawer.keys.form = null
    }
    Button {
        visible: !(drawer.keys.form && drawer.keys.form.drawer === "yours")
        text: "Add a key"
        onClicked: drawer.addKey("yours")
    }

    // ------------------------------------------------ SSH keys
    Heading {
        title: "SSH keys"
        text: "In ~/.ssh. The keyring keeps their passphrases and the agent gets them after the login, so you never type them."
    }
    Repeater {
        model: drawer.keys.ssh
        SettingRow {
            id: pair
            required property var modelData
            required property int index
            width: drawer.width
            last: pair.index === drawer.keys.ssh.length - 1
            title: pair.modelData.name
            text: pair.modelData.kept ? "Opens at the login: the keyring keeps its passphrase"
                : pair.modelData.encrypted ? "Asks for its passphrase on first use"
                : "Has no passphrase"
            Row {
                spacing: Theme.space2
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
                    iconName: "trash-2"
                    danger: true
                    onClicked: drawer.confirm("ssh", pair.modelData.name)
                }
                Timer { id: copiedKey; interval: 1600 }
            }
        }
    }
    Label {
        visible: drawer.keys.ssh.length === 0
        textStyle: "caption"
        color: Theme.textFaint
        text: "No SSH keys yet"
    }
    Column {
        visible: drawer.sshForm !== ""
        width: drawer.width
        spacing: Theme.space2
        topPadding: Theme.space2
        bottomPadding: Theme.space4
        TextField {
            id: sshField
            width: parent.width
            label: drawer.sshForm === "new" ? "Name" : "Passphrase of " + drawer.sshForm
            help: drawer.sshForm === "new" ? "The file in ~/.ssh; its passphrase is made for you and kept in the keyring" : ""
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
    Button {
        visible: drawer.sshForm === ""
        text: "Make a key"
        onClicked: drawer.openSsh("new")
    }

    // ------------------------------------------------ This machine
    Heading {
        title: "This machine"
        text: "Only root can read them, each encrypted for this machine. A key with a host goes to Nix as a token for it, for a private repository in the configuration."
    }
    Repeater {
        model: drawer.keys.machine
        KeysEntry {
            id: theirs
            required property var modelData
            required property int index
            width: drawer.width
            key: theirs.modelData
            value: drawer.keys.shown["machine/" + theirs.modelData.name] || ""
            last: theirs.index === drawer.keys.machine.length - 1
            onShow: drawer.keys.toggle("machine", theirs.modelData.name)
            onCopy: drawer.keys.copy("machine", theirs.modelData.name, theirs)
            onChange: drawer.edit("machine", theirs.modelData)
            onRemove: drawer.confirm("machine", theirs.modelData.name)
        }
    }
    Label {
        visible: drawer.keys.machine.length === 0
        textStyle: "caption"
        color: Theme.textFaint
        text: "No keys yet"
    }
    KeysForm {
        readonly property var open: drawer.keys.form
        visible: open !== null && open.drawer === "machine"
        width: drawer.width
        place: "machine"
        name: visible ? open.name : ""
        note: visible ? open.note : ""
        host: visible ? open.host : ""
        error: drawer.keys.formError
        busy: drawer.keys.saving
        onSave: (name, value, note, host) => drawer.keys.save("machine", name, value, note, host)
        onCancel: drawer.keys.form = null
    }
    Button {
        visible: !(drawer.keys.form && drawer.keys.form.drawer === "machine")
        text: "Add a key"
        onClicked: drawer.addKey("machine")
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
