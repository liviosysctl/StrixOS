// A key on Settings › Keys: its name, its note and what uses it, and what can be done with it.
// The value stays hidden until Show, in a well under the row; the page hides it again after
// 30 seconds and when it is left.
import QtQuick
import Strix

Column {
    id: entry

    required property var key
    /// The value, while it is shown
    property string value: ""
    property bool last: false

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

    SettingRow {
        width: parent.width
        last: entry.last && entry.value === ""
        title: entry.key.name
        text: entry.about()
        Row {
            spacing: Theme.space2
            Button {
                variant: "quiet"
                text: entry.value !== "" ? "Hide" : "Show"
                onClicked: entry.show()
            }
            Button {
                text: copiedTimer.running ? "Copied" : "Copy"
                onClicked: entry.copy()
            }
            Button {
                text: "Change"
                onClicked: entry.change()
            }
            IconButton {
                iconName: "trash-2"
                danger: true
                onClicked: entry.remove()
            }
        }
    }
    Timer { id: copiedTimer; interval: 1600 }

    // The value, in the mono of everything that is typed exactly
    Item {
        visible: entry.value !== ""
        width: parent.width
        height: well.height + Theme.space3
        Rectangle {
            id: well
            width: parent.width
            height: shownValue.implicitHeight + 2 * Theme.space3
            radius: Theme.radiusMd
            color: Theme.alpha(Theme.text, 0.04)
            border.width: Theme.lineHair
            border.color: Theme.border
            Label {
                id: shownValue
                x: Theme.space3
                y: Theme.space3
                width: parent.width - 2 * Theme.space3
                wrapMode: Text.WrapAnywhere
                textStyle: "code"
                color: Theme.text
                text: entry.value
            }
        }
    }
}
