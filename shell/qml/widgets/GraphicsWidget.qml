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

    component Busy: Item {
        Reading { id: busy; aside: load.covers; width: parent.width; caption: widget.small || widget.tall ? "Graphics" : widget.name; detail: widget.tall ? "" : widget.small && !isNaN(Graphics.heat) ? Math.round(Graphics.heat) + " °C" : ""; value: Words.percent(Graphics.load); unit: "%" }
        Graph { id: load; taken: busy.reach; anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 64 - Theme.space3; values: Graphics.loads; words: v => Words.percent(v) + " %" }
    }
    component Held: Store { value: Graphics.memoryUsed / Graphics.memoryTotal; note: Words.ofMemory(Graphics.memoryUsed, Graphics.memoryTotal) }
    component Facts: Column {
        id: facts
        Repeater { model: widget.facts; Entry { required property var modelData; width: facts.width; text: modelData[0]; value: modelData[1] } }
    }

    Item {
        anchors.fill: parent
        visible: widget.ready
        // Small: the load alone
        Busy { visible: widget.small; anchors.fill: parent }
        // Wide: the load, and what else it tells beside it
        Busy { visible: widget.wide; width: (parent.width - Theme.space5) / 2; height: parent.height }
        Item {
            visible: widget.wide
            anchors.right: parent.right
            width: (parent.width - Theme.space5) / 2
            height: parent.height
            Facts { y: -4; width: parent.width }
            Held { visible: widget.memory; anchors.bottom: parent.bottom; width: parent.width; strokes: 16 }
        }
        // Tall and large: over one another
        Busy { visible: widget.tall || widget.large; width: parent.width; height: parent.height - under.height - Theme.space4 }
        Column {
            id: under
            visible: widget.tall || widget.large
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: Theme.space2
            Held { visible: widget.memory; width: parent.width; strokes: widget.tall ? 16 : 24; aside: "Memory" }
            Facts { width: parent.width }
        }
    }
}
