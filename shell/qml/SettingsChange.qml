// One change made in Settings, in words, with Undo where it can be undone (SettingsChanges).
import QtQuick
import Strix

SettingsRow {
    id: root

    /// The list it is from (SettingsChanges)
    required property var changes
    /// { id, at, page, lines, canUndo, undone, undoes }
    required property var entry
    /// The day is said by a heading over it
    property bool dated: false

    readonly property var rest: root.entry.lines.slice(1)
    readonly property string when: {
        const at = new Date(root.entry.at * 1000)
        const today = new Date().toDateString() === at.toDateString()
        return root.dated || today ? Qt.formatTime(at, "HH:mm") : Qt.formatDateTime(at, "d MMM, HH:mm")
    }

    iconName: root.changes.icon(root.entry)
    title: root.entry.lines[0] + (!root.dated && root.rest.length > 0 ? ", and " + root.rest.length + " more" : "")
    text: root.entry.page + " · " + root.when + (root.entry.undoes ? " · undid an earlier change" : root.entry.undone ? " · undone" : "")
    opacity: root.entry.undone ? 0.55 : 1
    Button {
        visible: root.entry.canUndo
        iconName: "undo-2"
        text: "Undo"
        onClicked: root.changes.undo(root.entry)
    }
    // Under its day there is room for all of it
    below: Label {
        visible: root.dated && root.rest.length > 0
        width: parent ? parent.width : 0
        textStyle: "caption"
        color: Theme.textMuted
        wrapMode: Text.WordWrap
        text: root.rest.join("\n")
    }
}
