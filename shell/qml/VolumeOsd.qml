// The answer to the volume and brightness keys: an upright measure grows out of the frame at the right
// side of the screen (EdgePiece) and sinks back by itself after 1.5 seconds. It is a window of its own
// over everything, so over a film in full screen it grows out of the edge. Volume follows the default
// output of PipeWire; brightness goes through here (ipc: osd brightness 5%+), because the backlight
// tells nobody it changed.
// What a key or an action did that nothing else shows is said in words (Pill) at the bottom centre.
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
    /// What the measure shows, and whether it is there: "volume" or "brightness"
    property string kind: "volume"
    property bool shown: false
    /// Something is said in words
    property bool saying: false
    property real brightness: 0
    /// It shows a sound that is switched off: the level stays to be read, but nothing is lit
    readonly property bool muted: root.kind === "volume" && !!(root.sink && root.sink.audio && root.sink.audio.muted)
    readonly property real level: root.kind === "brightness" ? root.brightness
        : root.sink && root.sink.audio ? root.sink.audio.volume : 0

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
                    root.show("brightness")
                }
            }
        }
    }

    PwObjectTracker { objects: root.sink ? [root.sink] : [] }

    // PipeWire tells of a volume also when nothing changed for the ear: when an output wakes up,
    // when another output becomes the default, or when a program sets the same level again. Only
    // a real step (half a percent or more) or another mute shows the measure. Each one that shows is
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
        root.show("volume")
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

    function show(kind) {
        root.kind = kind
        root.shown = true
        hide.restart()
    }
    Timer { id: hide; interval: 1500; onTriggered: root.shown = false }

    Connections {
        target: Pill
        function onSaid() { root.saying = true; hush.restart() }
        function onUnsaid() { root.saying = false }
    }
    Timer { id: hush; interval: 1500; onTriggered: root.saying = false }

    // Keys pressed again keep it up; it grows from where it stands (motion.md)
    PanelWindow {
        visible: piece.rise > 0
        WlrLayershell.namespace: "strix-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors.right: true
        implicitWidth: piece.reach
        implicitHeight: piece.span + 2 * piece.over
        color: "transparent"
        mask: Region {}

        EdgePiece {
            id: piece
            side: Edges.Right
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            out: root.shown
            framed: Play.framed && !(ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.fullscreen)
            span: measure.height + 2 * Theme.space3

            Column {
                id: measure
                anchors.centerIn: parent
                spacing: Theme.space2
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textStyle: "caption"
                    font.weight: Font.Medium
                    color: root.muted ? Theme.textMuted : Theme.text
                    text: Math.round(root.level * 100)
                }
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: strokes.height
                    height: strokes.width
                    Ruler {
                        id: strokes
                        anchors.centerIn: parent
                        // Lit from below
                        rotation: -90
                        width: 4 * Theme.space6
                        still: 1
                        high: root.muted ? 0 : Math.min(1, root.level)
                        Behavior on high { NumberAnimation { duration: Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                    }
                }
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.kind === "brightness" ? "sun" : root.muted || root.level < 0.005 ? "volume-x" : "volume-2"
                    color: Theme.text
                }
            }
        }
    }

    // Shows and hides with a fade and 8px of rise (motion.md)
    Presence { id: presence; open: root.saying; leaveDuration: Theme.durBase }

    PanelWindow {
        visible: presence.present
        WlrLayershell.namespace: "strix-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors.bottom: true
        // 8px lower than the pill's place: the room it rises through
        margins.bottom: Theme.space7 + Theme.space2
        implicitWidth: words.width
        implicitHeight: words.height + Theme.space2
        color: "transparent"
        mask: Region {}

        Surface {
            id: words
            width: said.implicitWidth + 2 * Theme.space3
            height: Theme.control + 2 * Theme.space1
            elevation: "pop"
            opacity: presence.shown
            y: Theme.space2 * (1 - presence.shown)
            Row {
                id: said
                anchors.centerIn: parent
                spacing: Theme.space2
                readonly property bool cup: Pill.iconName === "coffee"
                Icon { visible: !said.cup; anchors.verticalCenter: parent.verticalCenter; name: Pill.iconName; color: Theme.text }
                Loader {
                    active: said.cup
                    visible: active
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: Cup {
                        id: cup
                        size: 24
                        full: Pill.on
                        color: full ? Theme.accentText : Theme.text
                        Component.onCompleted: again()
                        Connections { target: Pill; function onSaid() { cup.again() } }
                    }
                }
                Label { text: Pill.text; textStyle: "label"; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}
