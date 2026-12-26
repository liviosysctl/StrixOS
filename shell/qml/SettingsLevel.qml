// How loud a device of PipeWire is right now: strokes that light from the left, the way an engraver
// would draw it. It listens only while it is on screen.
import QtQuick
import Quickshell.Services.Pipewire
import Strix

Item {
    id: root

    /// The node of PipeWire, tracked by the one who shows it
    property var node: null
    property bool active: false

    readonly property int strokes: Math.floor((width + gap) / (Theme.lineBold + gap))
    readonly property int gap: 3
    /// From silence at -60 dB to full, 0 to 1
    property real level: 0
    readonly property real heard: monitor.peak > 0.001 ? Math.max(0, Math.min(1, 1 + Math.log(monitor.peak) / Math.LN10 / 3)) : 0
    // Up at once, down slowly: a short sound is seen
    onHeardChanged: if (heard > level) level = heard
    Timer { interval: 50; repeat: true; running: root.active && root.level > 0; onTriggered: root.level = Math.max(root.heard, root.level - 0.04) }

    implicitHeight: Theme.space2
    Accessible.ignored: true

    PwNodePeakMonitor { id: monitor; node: root.node; enabled: root.active && root.node !== null }

    Row {
        spacing: root.gap
        Repeater {
            model: root.strokes
            Rectangle {
                required property int index
                readonly property bool lit: index < Math.round(root.level * root.strokes)
                width: Theme.lineBold
                height: root.height
                radius: width / 2
                color: lit && index > root.strokes * 0.95 ? Theme.warning : lit ? Theme.mix(Theme.light, Theme.accentText, index / root.strokes) : Theme.text
                opacity: lit ? 0.85 : 0.14
            }
        }
    }
}
