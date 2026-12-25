// Sound in a quick panel: the volume of the output with its mute, the microphone's mute and
// volume, the volume of every app that plays right now, the outputs to switch between (speakers,
// headphones, HDMI) and the microphones to choose from, and the way to Settings › Sound.
import QtQuick
import Quickshell.Services.Pipewire
import Strix

QuickPanel {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var outputs: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink)
    readonly property var inputs: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && !n.isSink)
    PwObjectTracker { objects: [root.sink, root.source].filter(n => n).concat(root.outputs, root.inputs) }
    // What plays into the output right now, app by app
    PwNodeLinkTracker { id: playing; node: root.sink }
    readonly property var apps: playing.linkGroups.map(g => g.source).filter(n => n && n.isStream)
    PwObjectTracker { objects: root.apps }

    readonly property bool muted: !!(root.sink && root.sink.audio && root.sink.audio.muted)
    readonly property bool micMuted: !!(root.source && root.source.audio && root.source.audio.muted)

    readonly property bool heard: !!(root.sink && root.sink.audio)
    reading: !root.heard ? "None" : root.muted ? "Muted" : String(Math.round(root.sink.audio.volume * 100))
    unit: root.heard && !root.muted ? "%" : ""
    caption: root.heard ? "Volume, " + (root.sink.description || root.sink.nickname || root.sink.name) : "Speakers or headphones"

    Item {
        visible: root.heard
        width: parent.width
        height: Theme.control
        Slider {
            x: Theme.space2
            width: parent.width - 2 * Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            iconName: root.muted ? "volume-x" : "volume-2"
            Accessible.name: "Volume"
            from: 0
            to: 1
            value: root.sink && root.sink.audio ? root.sink.audio.volume : 0
            onMoved: {
                root.sink.audio.muted = false
                root.sink.audio.volume = value
            }
        }
    }
    ListRow {
        width: parent.width
        iconName: root.muted ? "volume-2" : "volume-x"
        text: root.muted ? "Unmute" : "Mute"
        visible: root.heard
        onClicked: root.sink.audio.muted = !root.sink.audio.muted
    }
    ListRow {
        width: parent.width
        visible: !!(root.source && root.source.audio)
        iconName: "mic"
        text: root.micMuted ? "Turn the microphone on" : "Turn the microphone off"
        detail: root.micMuted ? "Off" : "On"
        onClicked: root.source.audio.muted = !root.source.audio.muted
    }
    // How loud the microphone takes it
    Item {
        visible: !!(root.source && root.source.audio) && !root.micMuted
        width: parent.width
        height: Theme.control
        Slider {
            x: Theme.space2
            width: parent.width - 2 * Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            iconName: "mic"
            Accessible.name: "Volume of the microphone"
            from: 0
            to: 1
            value: root.source && root.source.audio ? root.source.audio.volume : 0
            onMoved: root.source.audio.volume = value
        }
    }

    // Every app that plays, with a volume of its own
    Repeater {
        model: root.apps
        Column {
            id: app
            required property var modelData
            width: parent.width
            Label {
                id: called
                x: Theme.space2
                width: parent.width - 2 * Theme.space2
                elide: Text.ElideRight
                textStyle: "caption"
                color: Theme.textMuted
                text: (app.modelData.properties && app.modelData.properties["application.name"]) || app.modelData.description || app.modelData.name
            }
            Item {
                width: parent.width
                height: Theme.control
                Slider {
                    x: Theme.space2
                    width: parent.width - 2 * Theme.space2
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: app.modelData.audio && app.modelData.audio.muted ? "volume-x" : "music"
                    Accessible.name: "Volume of " + called.text
                    from: 0
                    to: 1
                    enabled: !!app.modelData.audio
                    value: app.modelData.audio ? app.modelData.audio.volume : 0
                    onMoved: {
                        app.modelData.audio.muted = false
                        app.modelData.audio.volume = value
                    }
                }
            }
        }
    }

    // Where the sound goes, when there is a choice
    Repeater {
        model: root.outputs.length > 1 ? root.outputs : []
        ListRow {
            required property var modelData
            width: parent.width
            iconName: "volume-2"
            text: modelData.description || modelData.nickname || modelData.name
            selected: root.sink === modelData
            detail: root.sink === modelData ? "In use" : ""
            onClicked: Pipewire.preferredDefaultAudioSink = modelData
        }
    }
    // Where the sound comes from, when there is a choice
    Repeater {
        model: root.inputs.length > 1 ? root.inputs : []
        ListRow {
            required property var modelData
            width: parent.width
            iconName: "mic"
            text: modelData.description || modelData.nickname || modelData.name
            selected: root.source === modelData
            detail: root.source === modelData ? "In use" : ""
            onClicked: Pipewire.preferredDefaultAudioSource = modelData
        }
    }
    ListRow { width: parent.width; iconName: "settings"; text: "Sound settings"; onClicked: root.settings("sound") }
}
