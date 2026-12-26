// How loud it is, where the sound goes, and how loud each app is that plays. The wheel over the
// figure turns it up and down, a press on the figure mutes.
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import Strix
import qs.widgets.parts
import "read/words.js" as Words

DeskWidget {
    id: widget

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink ? sink.audio : null
    readonly property bool muted: !!audio && audio.muted
    readonly property real volume: audio ? audio.volume : 0
    readonly property var outputs: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink)
    PwObjectTracker { objects: widget.outputs }
    PwNodeLinkTracker { id: playing; node: widget.sink }
    readonly property var apps: playing.linkGroups.map(g => g.source).filter((n, i, all) => n && n.isStream && all.indexOf(n) === i)
    PwObjectTracker { objects: widget.apps }

    readonly property var source: Pipewire.defaultAudioSource
    readonly property var heard: source ? source.audio : null
    PwObjectTracker { objects: widget.source ? [widget.source] : [] }

    function name(node) { return node ? node.description || node.nickname || node.name : "No output" }
    function turn(by) { if (!audio) return; audio.muted = false; audio.volume = Math.max(0, Math.min(1, Math.round((audio.volume + by) * 100) / 100)) }

    component Head: Item {
        height: 86
        Reading { width: parent.width; caption: "Volume"; value: !widget.audio ? "–" : widget.muted ? "Muted" : Words.percent(widget.volume); unit: widget.audio && !widget.muted ? "%" : "" }
        // The sign mutes too, for those who look for it
        Act { visible: !!widget.audio; anchors.right: parent.right; anchors.rightMargin: -Theme.space2; y: 24; iconName: widget.muted ? "volume-x" : "volume-2"; what: widget.muted ? "Sound on" : "Mute"; onClicked: widget.audio.muted = !widget.audio.muted }
        WheelHandler { target: null; onWheel: event => widget.turn(event.angleDelta.y > 0 ? 0.02 : -0.02) }
    }
    component Loud: Slider {
        valueText: ""
        from: 0
        to: 1
        enabled: !!widget.audio
        value: widget.volume
        opacity: widget.muted ? 0.5 : 1
        onMoved: { widget.audio.muted = false; widget.audio.volume = value }
        Accessible.name: "Volume"
    }
    component Outputs: Column {
        id: outputs
        property int most: 4
        Repeater {
            model: widget.outputs.slice(0, outputs.most)
            ListRow {
                required property var modelData
                x: -Theme.space2
                width: outputs.width + 2 * Theme.space2
                text: widget.name(modelData)
                selected: modelData === widget.sink
                onClicked: Pipewire.preferredDefaultAudioSink = modelData
            }
        }
        Label { visible: widget.outputs.length === 0; width: parent.width; wrapMode: Text.Wrap; text: "No speakers, no headphones"; textStyle: "caption"; color: Theme.textMuted; topPadding: Theme.space2 }
    }
    component Apps: Column {
        id: apps
        property int most: 3
        Repeater {
            model: widget.apps.slice(0, apps.most)
            Item {
                id: app
                required property var modelData
                width: apps.width
                height: 30
                readonly property string title: (modelData.properties || {})["application.name"] || widget.name(modelData)
                Label { width: parent.width * 0.4; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: app.title }
                Slider { valueText: ""; anchors { right: parent.right; verticalCenter: parent.verticalCenter } width: parent.width * 0.56; Accessible.name: "Volume of " + app.title; from: 0; to: 1; value: app.modelData.audio ? app.modelData.audio.volume : 0; onMoved: app.modelData.audio.volume = value }
            }
        }
        Label { visible: widget.apps.length === 0; height: 30; text: "No app plays"; textStyle: "caption"; color: Theme.textMuted }
    }

    // Small: the figure, and the output under the slider
    Item {
        visible: !widget.large
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: parent.height
        Head { width: parent.width }
        Loud { y: widget.tall ? 96 : parent.height - height - 20; width: parent.width }
        Label { visible: !widget.tall; anchors.bottom: parent.bottom; width: parent.width; elide: Text.ElideRight; text: widget.wide ? (widget.apps.length === 0 ? "No app plays" : widget.apps.length === 1 ? "1 app plays" : widget.apps.length + " apps play") : widget.name(widget.sink); textStyle: "caption"; color: Theme.textMuted }
        Label { id: label; visible: widget.tall; y: 140; text: "Output"; textStyle: "caption"; color: Theme.textMuted }
        Outputs { id: few; visible: widget.tall; y: 160; width: parent.width; most: Math.floor((parent.height - y - 60) / 30) }
        Label { visible: widget.tall; y: few.y + few.height + Theme.space3; text: "Apps"; textStyle: "caption"; color: Theme.textMuted }
        Apps { visible: widget.tall; y: few.y + few.height + Theme.space3 + 18; width: parent.width; most: Math.max(1, Math.floor((parent.height - y) / 30)) }
    }
    Outputs { visible: widget.wide; anchors.right: parent.right; y: -7; width: (parent.width - Theme.space5) / 2; most: 5 }
    // Large: the outputs and the apps
    Item {
        visible: widget.large
        anchors.fill: parent
        Head { width: parent.width }
        Loud { y: 96; width: parent.width }
        Label { y: 136; text: "Output"; textStyle: "caption"; color: Theme.textMuted }
        Outputs { id: ways; y: 156; width: parent.width; most: Math.max(2, Math.floor((parent.height - 156 - 60 - 60) / 30)) }
        // The microphone, where there is one
        Item {
            id: speak
            visible: !!widget.heard && parent.height - y > 130
            y: ways.y + ways.height + Theme.space3
            width: parent.width
            height: visible ? 48 : 0
            Label { width: parent.width; elide: Text.ElideRight; text: "Microphone, " + widget.name(widget.source).replace(/^Microphone,? */, ""); textStyle: "caption"; color: Theme.textMuted }
            Slider { valueText: ""; y: 18; width: parent.width - 36; from: 0; to: 1; opacity: widget.heard && widget.heard.muted ? 0.5 : 1; value: widget.heard ? widget.heard.volume : 0; onMoved: widget.heard.volume = value; Accessible.name: "Microphone" }
            Act { y: 18; anchors { right: parent.right; rightMargin: -Theme.space2 } iconName: widget.heard && widget.heard.muted ? "" : "mic"; sign: iconName === "" ? "mic-off" : ""; what: widget.heard && widget.heard.muted ? "Microphone on" : "Microphone off"; onClicked: widget.heard.muted = !widget.heard.muted }
        }
        Label { y: speak.y + speak.height + (speak.visible ? Theme.space3 : 0); text: "Apps"; textStyle: "caption"; color: Theme.textMuted }
        Apps { y: speak.y + speak.height + (speak.visible ? Theme.space3 : 0) + 18; width: parent.width; most: Math.max(1, Math.floor((parent.height - y) / 30)) }
    }
}
