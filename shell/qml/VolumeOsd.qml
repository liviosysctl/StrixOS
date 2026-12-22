// The answer to the volume and brightness keys (Osd in StrixUI): a pill at the bottom centre that
// leaves by itself after 1.5 seconds. Volume follows the default output of PipeWire; brightness
// goes through here (ipc: osd brightness 5%+), because the backlight tells nobody it changed.
// It also says in words what a key or an action did that nothing else shows (Pill).
// A step of the volume also ticks, so the ear knows how loud it is now; brightness is seen and
// stays silent.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Strix

Scope {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    property bool shown: false
    /// "volume", "brightness" or "words": what the pill shows
    property string kind: "volume"
    property real brightness: 0

    IpcHandler {
        target: "osd"
        function brightness(step: string): void {
            light.command = ["brightnessctl", "-m", "-e4", "-n2", "set", step]
            light.running = true
        }
    }

    // brightnessctl -m prints device,class,value,percent,max
    Process {
        id: light
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split("\n").pop().split(",")
                if (f.length >= 5 && Number(f[4]) > 0) {
                    root.brightness = Number(f[2]) / Number(f[4])
                    root.kind = "brightness"
                    root.flash()
                }
            }
        }
    }

    PwObjectTracker { objects: root.sink ? [root.sink] : [] }

    // PipeWire tells of a volume also when nothing changed for the ear: when an output wakes up,
    // when another output becomes the default, or when a program sets the same level again. Only
    // a real step (half a percent or more) or another mute shows the pill. Each one that shows is
    // logged with the output, so whoever moved the volume can be found in the journal.
    property real lastVolume: -1
    property bool lastMuted: false
    property var lastSink: null
    function heard() {
        const audio = root.sink && root.sink.audio
        if (!audio) return
        const volume = audio.volume, muted = audio.muted
        const known = root.lastSink === root.sink && root.lastVolume >= 0
        const moved = Math.abs(volume - root.lastVolume) >= 0.005 || muted !== root.lastMuted
        root.lastSink = root.sink
        root.lastVolume = volume
        root.lastMuted = muted
        if (!known || !moved) return
        console.info("volume of " + (root.sink.description || root.sink.name) + ": "
            + Math.round(volume * 100) + "%" + (muted ? ", muted" : ""))
        root.kind = "volume"
        root.flash()
        if (!muted) root.tick()
    }
    onSinkChanged: { root.lastSink = null; root.heard() }

    // The tick of a step. While a key is held or a slider dragged it comes a few times a second
    // at most (Sounds); the level the volume comes to rest on is always heard
    function tick() {
        if (Sounds.play("volume")) rest.stop()
        else rest.restart()
    }
    Timer { id: rest; interval: 200; onTriggered: Sounds.play("volume") }

    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumeChanged() { root.heard() }
        function onMutedChanged() { root.heard() }
    }

    Connections {
        target: Pill
        function onSaid() { root.kind = "words"; root.flash() }
        function onUnsaid() { if (root.kind === "words") root.shown = false }
    }

    function flash() {
        root.shown = true
        hide.restart()
    }

    Timer { id: hide; interval: 1500; onTriggered: root.shown = false }

    // Shows and hides with a fade and 8px of rise; keys pressed again keep it up (motion.md)
    Presence { id: presence; open: root.shown; leaveDuration: Theme.durBase }

    PanelWindow {
        visible: presence.present
        WlrLayershell.namespace: "strix-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors.bottom: true
        // 8px lower than the pill's place: the room it rises through
        margins.bottom: Theme.space7 + Theme.space2
        implicitWidth: root.kind === "words" ? words.width : osd.implicitWidth
        implicitHeight: osd.implicitHeight + Theme.space2
        color: "transparent"
        mask: Region {}

        Surface {
            id: words
            visible: root.kind === "words"
            width: said.implicitWidth + 2 * Theme.space3
            height: osd.implicitHeight
            elevation: "pop"
            opacity: presence.shown
            y: Theme.space2 * (1 - presence.shown)
            Row {
                id: said
                anchors.centerIn: parent
                spacing: Theme.space2
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Pill.piece !== "" ? 28 : Theme.icon
                    height: width
                    Icon { visible: !drawn.there; anchors.centerIn: parent; name: Pill.iconName; color: Theme.text }
                    Drawing { id: drawn; anchors.fill: parent; needed: Pill.piece !== ""; piece: Pill.piece }
                }
                Label { text: Pill.text; textStyle: "label"; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
            }
        }

        Osd {
            id: osd
            visible: root.kind !== "words"
            // Cut in from its symbol like an engraving each time it comes
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) osd.engrave(Theme.space3 + Theme.icon / 2, osd.height / 2) }
            }
            iconName: root.kind === "brightness" ? "sun"
                : root.sink && root.sink.audio && root.sink.audio.muted ? "volume-x" : "volume-2"
            value: root.kind === "brightness" ? root.brightness
                : root.sink && root.sink.audio ? root.sink.audio.volume : 0
            opacity: presence.shown
            y: Theme.space2 * (1 - presence.shown)
        }
    }
}
