// One hotkey on Settings › Hotkeys: what it does and its keys. A press anywhere on it waits for the
// new keys; at the right a changed one goes back to what it was, one of your own is removed.
import QtQuick
import Strix

SettingsRow {
    id: root

    /// { id, title, group, target, keys, added, changed }
    required property var entry
    property bool recording: false
    /// Names its group: the list shows what a search found
    property bool grouped: false
    signal reset()
    signal remove()

    readonly property bool gone: !root.entry.keys

    /// What it acts on, where that says more than the heading over it
    readonly property string described: {
        const target = root.entry.target || ""
        if (root.grouped) return root.entry.group
        // The heading over it says it already: "Learn" under Learn
        return target === root.entry.title || root.entry.group.toLowerCase().startsWith(target.toLowerCase()) ? "" : target
    }

    title: root.entry.title
    text: root.described
    pressable: true
    reachable: true
    onRecordingChanged: if (recording) flash()

    Label {
        visible: root.recording || root.gone
        anchors.verticalCenter: parent.verticalCenter
        textStyle: "caption"
        color: root.recording ? Theme.accentText : Theme.textFaint
        text: root.recording ? "Press the new keys" : "No keys"
    }
    KeyCaps {
        visible: !root.recording && !root.gone
        anchors.verticalCenter: parent.verticalCenter
        keys: root.entry.keys || ""
    }
    // Most hotkeys are as they came: the button is made only for the others
    Loader {
        active: !!(root.entry.added || root.entry.changed)
        visible: active
        anchors.verticalCenter: parent.verticalCenter
        readonly property real grown: item?.grown ?? 0
        sourceComponent: root.entry.added ? bin : original
        Component { id: bin; SettingsBin { what: root.entry.title; onClicked: root.remove() } }
        Component {
            id: original
            IconButton {
                id: tail
                iconName: "undo-2"
                Accessible.name: "Back to the original keys"
                onClicked: root.reset()
                ToolTip { text: tail.Accessible.name; visible: tail.hovered }
            }
        }
    }
}
