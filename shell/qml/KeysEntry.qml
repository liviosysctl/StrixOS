// A key on Settings › Keys: its name, its note and what uses it, and what can be done with it.
// The value stays hidden until Show, under the row; the page hides it again after 30 seconds and
// when it is left.
import QtQuick
import Strix

SettingsRow {
    id: entry

    required property var key
    /// The value, while it is shown
    property string value: ""

    signal show()
    signal copy()
    signal change()
    signal remove()

    /// The copy went to the clipboard: the button says so for a moment
    function copied() { copiedTimer.restart() }

    /// "Strix-App on GitHub, used by Nix for github.com, changed 10 Dec 2026"
    function about() {
        const parts = []
        if (entry.key.note) parts.push(entry.key.note)
        const uses = entry.key.uses || []
        if (uses.length > 0) parts.push("used by " + uses.join(" and "))
        if (entry.key.changed) parts.push("changed " + Qt.formatDate(new Date(entry.key.changed * 1000), "d MMM yyyy"))
        const line = parts.join(", ")
        return line.charAt(0).toUpperCase() + line.slice(1)
    }

    title: entry.key.name
    text: entry.about()
    below: Label {
        visible: entry.value !== ""
        width: parent ? parent.width : 0
        wrapMode: Text.WrapAnywhere
        textStyle: "code"
        text: entry.value
    }

    Button { variant: "quiet"; text: entry.value !== "" ? "Hide" : "Show"; onClicked: entry.show() }
    Button { text: copiedTimer.running ? "Copied" : "Copy"; onClicked: entry.copy() }
    Button { text: "Change"; onClicked: entry.change() }
    IconButton {
        id: drop
        iconName: "trash-2"
        danger: true
        Accessible.name: "Delete " + entry.key.name
        onClicked: entry.remove()
        ToolTip { text: "Delete"; visible: drop.hovered }
    }
    Timer { id: copiedTimer; interval: 1600 }
}
