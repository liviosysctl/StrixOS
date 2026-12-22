// The volume of a device or an app of PipeWire: mute at the left, the slider beside it.
import QtQuick
import Strix

Row {
    id: root

    /// The node of PipeWire, tracked by the one who shows it
    property var node: null
    readonly property var audio: root.node ? root.node.audio : null
    readonly property bool muted: !!(root.audio && root.audio.muted)
    /// It takes sound in: only its own button turns it on again
    property bool microphone: false

    spacing: Theme.space2
    enabled: !!root.audio

    IconButton {
        id: mute
        anchors.verticalCenter: parent.verticalCenter
        iconName: root.microphone ? "mic" : root.muted ? "volume-x" : "volume-2"

        // The icons have no microphone that is off: a stroke through it
        Rectangle {
            visible: root.microphone && root.muted
            anchors.centerIn: parent
            width: Theme.icon + Theme.space1
            height: Theme.lineBold
            rotation: 45
            color: Theme.text
        }
        Accessible.name: root.muted ? "Unmute" : "Mute"
        onClicked: root.audio.muted = !root.audio.muted
        ToolTip { text: root.muted ? "Unmute" : "Mute"; visible: mute.hovered }
    }
    Slider {
        anchors.verticalCenter: parent.verticalCenter
        width: root.width - mute.width - root.spacing
        from: 0
        to: 1
        stepSize: 0.05
        value: root.audio ? root.audio.volume : 0
        valueText: root.muted ? "Off" : Math.round(value * 100) + "%"
        Accessible.name: "Volume"
        // A speaker that is moved is heard; a microphone that is off stays off
        onMoved: { if (!root.microphone) root.audio.muted = false; root.audio.volume = value }
    }
}
