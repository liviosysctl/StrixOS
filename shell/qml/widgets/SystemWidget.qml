// Processor and memory: how busy the one is, over the last two minutes, and how full the other.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    /// What the small one shows: "processor" or "memory"
    property string first: "processor"

    opens: "Open the system monitor"
    onOpened: Quickshell.execDetached(["uwsm", "app", "--", "strix-monitor"])

    Use { of: Load; when: widget.live }
    Use { of: Programs; when: widget.live && widget.large }

    component Busy: Item {
        Reading { id: figure; width: parent.width; caption: "Processor"; value: Load.ready ? Words.percent(Load.load) : "–"; unit: "%"; detail: widget.small ? "" : Load.cores + " cores" }
        Graph { taken: figure.reach; anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 64 - Theme.space3; values: Load.loads; words: v => Words.percent(v) + " %" }
    }
    component Full: Round { caption: "Memory"; detail: Load.memoryTotal > 0 ? Words.memory(Load.memoryTotal) : ""; value: Load.memoryTotal > 0 ? Load.memory : NaN; label: Load.memoryTotal > 0 ? Words.memory(Load.memoryUsed) : "" }

    // Small: one of the two. Wide and tall: both, beside or over one another
    readonly property real half: (width - 2 * padding - Theme.space5) / 2
    Busy {
        visible: !widget.small || widget.first !== "memory"
        width: widget.wide || widget.large ? widget.half : parent.width
        height: widget.tall ? parent.height - 142 - Theme.space4 : widget.large ? parent.height - most.height - Theme.space4 : parent.height
    }
    Full {
        visible: !widget.small || widget.first === "memory"
        anchors { right: parent.right; bottom: widget.large ? undefined : parent.bottom }
        width: widget.wide || widget.large ? widget.half : parent.width
        height: widget.tall ? 142 : widget.large ? parent.height - most.height - Theme.space4 : parent.height
    }
    // Large: under them who takes the most
    Column {
        id: most
        visible: widget.large
        anchors.bottom: parent.bottom
        width: parent.width
        Repeater {
            model: widget.large ? Math.max(5, Math.min(10, 5 + (widget.rows - 4) * 2)) : 0
            Entry {
                required property int index
                readonly property var program: Programs.busiest[index] || null
                width: most.width
                height: 28
                text: program ? program.name : ""
                value: !program ? "" : program.share < 0.01 ? "< 1 %" : Words.percent(program.share) + " %"
                share: program ? program.share / Math.max(0.0001, Programs.busiest[0].share) : NaN
            }
        }
    }
}
