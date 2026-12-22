// Settings › Sound: where the sound goes and where it comes from, each device with its volume and
// how loud it is right now, the apps that play, and the sounds of the desktop itself (Sounds).
// PipeWire through Quickshell.Services.Pipewire; the choice is PipeWire's default device.
import QtQuick
import Quickshell.Services.Pipewire
import Strix

SettingsPage {
    id: page

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var devices: Pipewire.nodes.values.filter(n => n.audio && !n.isStream)
    readonly property var outputs: page.devices.filter(n => n.isSink)
    readonly property var inputs: page.devices.filter(n => !n.isSink)
    PwObjectTracker { objects: page.devices }
    // What plays into the output right now, app by app
    PwNodeLinkTracker { id: playing; node: page.sink }
    readonly property var apps: playing.linkGroups.map(g => g.source).filter(n => n && n.isStream)
    PwObjectTracker { objects: page.apps }

    function called(node) { return node.description || node.nickname || node.name }
    status: page.sink && page.sink.audio
        ? page.called(page.sink) + (page.sink.audio.muted ? ", muted" : ", " + Math.round(page.sink.audio.volume * 100) + "%") : "No speakers or headphones"

    SettingsGroup {
        title: "Output"
        Repeater {
            model: page.outputs
            SettingsDevice {
                required property var modelData
                row: chosen ? "output" : ""
                node: modelData
                chosen: page.sink === modelData
                active: page.active
                onPressed: Pipewire.preferredDefaultAudioSink = modelData
            }
        }
        SettingsEmpty {
            visible: page.outputs.length === 0
            iconName: "volume-x"
            standsFor: ["output"]
            title: "No speakers or headphones"
            text: "Plug some in, or connect them on the page Bluetooth."
            action: "Open Bluetooth"
            onTriggered: page.settings.go("bluetooth", "")
        }
    }

    SettingsGroup {
        title: "Microphone"
        Repeater {
            model: page.inputs
            SettingsDevice {
                required property var modelData
                row: chosen ? "input" : ""
                node: modelData
                chosen: Pipewire.defaultAudioSource === modelData
                active: page.active
                microphone: true
                onPressed: Pipewire.preferredDefaultAudioSource = modelData
            }
        }
        SettingsEmpty {
            visible: page.inputs.length === 0
            iconName: "mic"
            standsFor: ["input"]
            title: "No microphone"
            text: "Plug one in and it shows up here."
        }
    }

    SettingsGroup {
        title: "Playing now"
        visible: page.apps.length > 0
        Repeater {
            model: page.apps
            SettingsRow {
                required property var modelData
                iconName: "music"
                title: modelData.properties && modelData.properties["application.name"] || page.called(modelData)
                SettingsVolume { width: 260; node: modelData }
            }
        }
    }

    SettingsGroup {
        title: "The desktop itself"
        SettingsSwitch {
            row: "desktop"
            title: "Sounds of the desktop"
            text: "Short, soft sounds for messages, locking, switches and devices"
            checked: Desktop.sounds
            onToggled: on => {
                Desktop.set("sounds", on)
                if (on) Sounds.play("notify")
            }
        }
        // Only where the machine has the voice (desktop.voice, packages/say)
        SettingsSwitch {
            visible: ApVoice.program !== ""
            row: "voice"
            title: "Voice of Aperture"
            text: "GLaDOS and the staff say aloud what they announce"
            checked: Desktop.voice
            onToggled: on => {
                Desktop.set("voice", on)
                if (on) ApStage.play([{ scene: "say", who: "glados", text: "The voice is on." }])
            }
        }
    }
}
