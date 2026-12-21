// Settings › Sound: where the sound goes and where it comes from, with the volume of each, and the
// sounds of the desktop (Sounds). PipeWire through Quickshell.Services.Pipewire; the choice is
// PipeWire's default device.
import QtQuick
import Quickshell.Services.Pipewire
import Strix

SettingsPage {
    id: page

    /// The head of the page: the volume of the output in use
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool heard: !!(page.sink && page.sink.audio)
    readonly property string reading: !page.heard ? "None" : page.sink.audio.muted ? "Muted" : String(Math.round(page.sink.audio.volume * 100))
    readonly property string unit: page.heard && !page.sink.audio.muted ? "%" : ""
    readonly property string caption: page.heard ? (page.sink.description || page.sink.nickname || page.sink.name) : "No output"

    readonly property var devices: Pipewire.nodes.values.filter(n => n.audio && !n.isStream)
    readonly property var outputs: page.devices.filter(n => n.isSink)
    readonly property var inputs: page.devices.filter(n => !n.isSink)

    PwObjectTracker { objects: page.devices }

    // A device: its whole name and whether it is in use on the first line, its volume over the
    // full width under it, so a long name is never cut for the slider
    component Device: Item {
        id: device
        required property var node
        required property bool chosen
        property bool output: true
        /// Set by the group: the last row draws no line under it
        property bool last: false
        readonly property real level: node.audio ? node.audio.volume : 0
        readonly property bool muted: !!(node.audio && node.audio.muted)
        width: parent.width
        implicitHeight: Math.ceil((lines.implicitHeight + 2 * Theme.space3) / Theme.space1) * Theme.space1

        Column {
            id: lines
            y: Theme.space3
            width: parent.width
            spacing: Theme.space2
            Item {
                width: parent.width
                height: Math.max(words.implicitHeight, use.height)
                Column {
                    id: words
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (use.visible ? use.width + Theme.space3 : 0)
                    Label { width: parent.width; text: device.node.description || device.node.nickname || device.node.name; textStyle: "label"; elide: Text.ElideRight }
                    Label { width: parent.width; visible: device.chosen; text: device.output ? "The sound plays here" : "Listened to"; textStyle: "caption"; color: Theme.accentText }
                }
                Button {
                    id: use
                    visible: !device.chosen
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Use"
                    onClicked: {
                        if (device.output) Pipewire.preferredDefaultAudioSink = device.node
                        else Pipewire.preferredDefaultAudioSource = device.node
                    }
                }
            }
            Row {
                width: parent.width
                spacing: Theme.space3
                IconButton {
                    id: mute
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: device.muted ? "x" : "volume-2"
                    onClicked: if (device.node.audio) device.node.audio.muted = !device.node.audio.muted
                }
                Slider {
                    anchors.verticalCenter: parent.verticalCenter
                    // The slider shows its value itself
                    width: parent.width - mute.width - parent.spacing
                    from: 0
                    to: 1
                    value: device.level
                    onMoved: if (device.node.audio) device.node.audio.volume = value
                }
            }
        }

        Rectangle {
            visible: !device.last
            anchors.bottom: parent.bottom
            width: parent.width
            height: Theme.lineHair
            color: Theme.border
        }
    }

    SettingGroup {
        title: "Output"
        Label { visible: page.outputs.length === 0; textStyle: "body"; color: Theme.textFaint; text: "No speakers or headphones found." }
        Repeater {
            model: page.outputs
            Device { required property var modelData; node: modelData; chosen: Pipewire.defaultAudioSink === modelData }
        }
    }

    SettingGroup {
        title: "Input"
        Label { visible: page.inputs.length === 0; textStyle: "body"; color: Theme.textFaint; text: "No microphone found." }
        Repeater {
            model: page.inputs
            Device { required property var modelData; node: modelData; chosen: Pipewire.defaultAudioSource === modelData; output: false }
        }
    }

    SettingGroup {
        title: "The desktop"
        SettingRow {
            width: parent.width
            last: ApVoice.program === ""
            title: "Sounds of the desktop"
            text: "Soft, short sounds for locking, messages, the volume, switches, panels and devices, in the key of the god"
            Switch {
                checked: Desktop.sounds
                onToggled: {
                    Desktop.set("sounds", checked)
                    if (checked) Sounds.play("notify")
                }
            }
        }
        // Only where the machine has the voice (desktop.voice, packages/say)
        SettingRow {
            visible: ApVoice.program !== ""
            width: parent.width
            last: true
            title: "Voice of Aperture"
            text: "What GLaDOS and the staff announce is read aloud after a gong, by a voice made on this machine"
            Switch {
                checked: Desktop.voice
                onToggled: {
                    Desktop.set("voice", checked)
                    if (checked) ApStage.play([{ scene: "say", who: "glados", text: "The voice is on." }])
                }
            }
        }
    }
}
