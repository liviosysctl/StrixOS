// A speaker or a microphone on Settings › Sound: a press anywhere makes it the one in use, the volume
// at the right is its own, and under the one in use strokes show how loud it is.
import QtQuick
import Strix

SettingsRow {
    id: root

    /// The node of PipeWire, tracked by the page
    required property var node
    property bool chosen: false
    property bool microphone: false
    property bool active: false

    title: root.node.description || root.node.nickname || root.node.name
    pressable: !root.chosen

    mark: RadioButton {
        checked: root.chosen
        Accessible.name: root.title
        // What is in use is PipeWire's to say
        onClicked: {
            checked = Qt.binding(() => root.chosen)
            if (!root.chosen) root.pressed()
        }
    }
    SettingsVolume { width: 240; node: root.node; microphone: root.microphone }

    below: SettingsLevel {
        visible: root.chosen
        width: parent.width
        node: root.chosen ? root.node : null
        active: root.active && root.chosen
    }
}
