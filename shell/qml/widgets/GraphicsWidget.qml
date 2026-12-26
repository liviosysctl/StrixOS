// The graphics card: how busy it is, how full its memory, how warm it runs and what it draws.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    opens: "Open the system monitor"
    onOpened: Quickshell.execDetached(["uwsm", "app", "--", "strix-monitor"])

    Use { of: Graphics; when: widget.live }
    readonly property bool ready: Graphics.state === "ready"
    readonly property bool memory: !isNaN(Graphics.memoryTotal) && Graphics.memoryTotal > 0
    readonly property string name: Graphics.name.replace(/^GeForce /, "") || "Graphics"
    /// What the card tells beside its load: [what, value]
    readonly property var facts: {
        const out = []
        if (!isNaN(Graphics.heat)) out.push(["Temperature", Math.round(Graphics.heat) + " °C"])
        if (!isNaN(Graphics.power)) out.push(["Power", Math.round(Graphics.power) + " W"])
        if (!isNaN(Graphics.fan)) out.push(["Fan", Graphics.fan < 0.01 ? "Still" : Words.percent(Graphics.fan) + " %"])
        return out
    }

    Nothing {
        visible: !widget.ready
        iconName: "monitor"
        title: Graphics.state === "asleep" ? "The card is asleep" : Graphics.state === "none" ? "No card tells its load" : ""
        text: Graphics.state === "asleep" ? "It rests until a game or a program needs it." : Graphics.state === "none" ? "Only AMD and NVIDIA cards say how busy they are." : ""
    }

    readonly property string heat: isNaN(Graphics.heat) ? "" : Math.round(Graphics.heat) + " °C"
    readonly property real half: (width - 2 * padding - Theme.space5) / 2

    component Busy: Round { caption: widget.small || widget.tall ? "Graphics" : widget.name; value: Graphics.load; label: widget.small && widget.heat !== "" ? widget.heat : "Load" }
    component Line: Graph { values: Graphics.loads; words: v => Words.percent(v) + " %" }
    component Held: Store { value: Graphics.memoryUsed / Graphics.memoryTotal; note: Words.ofMemory(Graphics.memoryUsed, Graphics.memoryTotal) }
    component Facts: Column {
        id: facts
        Repeater { model: widget.facts; Entry { required property var modelData; width: facts.width; text: modelData[0]; value: modelData[1] } }
    }

    Item {
        anchors.fill: parent
        visible: widget.ready
        // The load, on a scale; small it is all there is
        Busy {
            id: busy
            width: widget.wide || widget.large ? widget.half : parent.width
            height: widget.tall || widget.large ? 142 : parent.height
        }
        // Wide: beside it what else the card tells
        Item {
            visible: widget.wide || widget.large
            anchors.right: parent.right
            width: widget.half
            height: busy.height
            Facts { y: -4; width: parent.width }
            Held { visible: widget.memory; anchors.bottom: parent.bottom; width: parent.width; strokes: 16 }
        }
        // Tall: under it, and with room the last minutes
        Line {
            visible: (widget.tall || widget.large) && height >= 44
            y: busy.height + Theme.space3
            width: parent.width
            height: parent.height - y - (under.visible ? under.height + Theme.space3 : 0)
        }
        Column {
            id: under
            visible: widget.tall
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: Theme.space2
            Facts { width: parent.width }
            Held { visible: widget.memory; width: parent.width; strokes: 12; aside: "Memory" }
        }
    }
}
