// What a version of the system changed against the one before it, package beside its versions, on
// Settings › Versions. A long list shows its first lines and opens in full.
import QtQuick
import Strix

Column {
    id: root

    /// [{ name, change }], null while it is read
    property var entries: []
    property bool whole: false
    readonly property int first: 12
    readonly property int count: root.entries ? root.entries.length : 0

    onEntriesChanged: whole = false
    spacing: Theme.space1

    Label {
        visible: root.entries !== null && root.count === 0
        textStyle: "caption"
        color: Theme.textMuted
        text: "No package changed its version."
    }
    SettingsWait { visible: root.entries === null; width: root.width; rows: 3; row: Theme.space5; Accessible.name: "Reading the changes" }
    Repeater {
        model: root.count > 0 ? (root.whole ? root.entries : root.entries.slice(0, root.first)) : []
        Item {
            id: line
            required property var modelData
            width: root.width
            height: name.height
            Label { id: name; width: parent.width * 0.42; textStyle: "caption"; text: line.modelData.name; elide: Text.ElideRight }
            Label { x: parent.width * 0.42 + Theme.space3; width: parent.width - x; textStyle: "caption"; color: Theme.textMuted; text: line.modelData.change; elide: Text.ElideRight }
        }
    }
    Button {
        visible: !root.whole && root.count > root.first
        variant: "quiet"
        text: "Show " + (root.count - root.first) + " more"
        onClicked: root.whole = true
    }
}
