// Adding or changing a key on Settings › Keys. The value is typed like a password and never
// shown here. A key of the machine can name a host: Nix then sends it there as a token, for a
// private repository in the configuration. A name does not change; a key with another name is a
// new key.
import QtQuick
import Strix

Column {
    id: form

    /// "yours" or "machine"
    property string place: "yours"
    /// The key being changed; empty for a new one
    property string name: ""
    property string note: ""
    property string host: ""
    property string error: ""
    property bool busy: false

    signal save(string name, string value, string note, string host)
    signal cancel()

    readonly property bool fresh: form.name === ""
    readonly property string chosen: form.fresh ? nameField.text.trim() : form.name
    readonly property bool fits: /^[a-z0-9][a-z0-9_-]{0,63}$/.test(form.chosen)

    /// A form that opens again, or for another key, starts empty
    function reset() {
        nameField.text = ""
        valueField.text = ""
        noteField.text = form.note
        hostField.text = form.host
    }
    onVisibleChanged: if (visible) {
        reset()
        // Where one types first
        Qt.callLater(() => (form.fresh ? nameField : valueField).field.forceActiveFocus())
    }
    onNameChanged: if (visible) reset()

    // As wide as a name and a token need, not as the page
    width: Math.min(parent ? parent.width : 400, 400)
    spacing: Theme.space2
    topPadding: Theme.space3
    bottomPadding: Theme.space4

    Label {
        textStyle: "label"
        color: Theme.text
        text: form.fresh ? "A new key" : "A new value for " + form.name
    }
    TextField {
        id: nameField
        visible: form.fresh
        width: parent.width
        label: "Name"
        help: "Apps ask for the key by this name."
        placeholderText: "github-token"
        error: nameField.text !== "" && !form.fits ? "Small letters, digits and dashes only" : ""
    }
    TextField {
        id: valueField
        width: parent.width
        label: "Value"
        echoMode: TextInput.Password
        onAccepted: saveButton.clicked()
    }
    TextField {
        id: noteField
        width: parent.width
        label: "Note"
        placeholderText: "What it is for"
    }
    TextField {
        id: hostField
        visible: form.place === "machine"
        width: parent.width
        label: "Host for Nix"
        help: "Nix sends the key as a token to this host. Empty if Nix does not use it."
        placeholderText: "github.com"
    }
    Label {
        visible: form.error !== ""
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "caption"
        color: Theme.error
        text: form.error
    }
    Row {
        spacing: Theme.space2
        Button {
            id: saveButton
            text: "Save"
            variant: "primary"
            loading: form.busy
            enabled: form.fits && valueField.text !== "" && !form.busy
            onClicked: form.save(form.chosen, valueField.text, noteField.text.trim(), hostField.text.trim())
        }
        Button {
            text: "Cancel"
            variant: "quiet"
            onClicked: form.cancel()
        }
    }
}
