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

    component Busy: Reading { caption: "Processor"; value: Load.ready ? Words.percent(Load.load) : "–"; unit: "%"; detail: widget.small ? "" : Load.cores + " cores" }
    component Full: Reading { caption: "Memory"; value: Words.percent(Load.memory); unit: "%" }
    component Line: Graph { values: Load.loads; words: v => Words.percent(v) + " %" }
    component Held: Store { value: Load.memory; note: Words.ofMemory(Load.memoryUsed, Load.memoryTotal) }

    // Small: one of the two
    Busy { id: one; aside: oneLine.covers; visible: widget.small && widget.first !== "memory"; width: parent.width }
    Line { id: oneLine; taken: one.reach; visible: widget.small && widget.first !== "memory"; anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 64 - Theme.space3 }
    Full { visible: widget.small && widget.first === "memory"; width: parent.width }
    Held { visible: widget.small && widget.first === "memory"; anchors.bottom: parent.bottom; width: parent.width }

    // Wide and tall: both, beside or over one another
    Item {
        visible: widget.wide || widget.tall
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: widget.wide ? parent.height : parent.height - 142 - Theme.space4
        Busy { id: two; aside: twoLine.covers; width: parent.width }
        Line { id: twoLine; taken: two.reach; anchors.bottom: parent.bottom; width: parent.width; height: parent.height - 64 - Theme.space3 }
    }
    Item {
        visible: widget.wide || widget.tall
        anchors { right: parent.right; bottom: parent.bottom }
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: widget.wide ? parent.height : 142
        Full { width: parent.width }
        Held { anchors.bottom: parent.bottom; width: parent.width }
    }

    // Large: the two figures, the line of the one, the fill of the other, and who takes the most
    Item {
        visible: widget.large
        anchors.fill: parent
        readonly property real half: (width - Theme.space5) / 2
        Busy { width: parent.half }
        Full { x: parent.half + Theme.space5; width: parent.half }
        Line { y: 64 + Theme.space3; width: parent.width; height: Math.max(48, parent.height - y - fill.height - most.height - Theme.space4 - Theme.space3) }
        Store { id: fill; anchors { bottom: most.top; bottomMargin: Theme.space3 } width: parent.width; strokes: 16; value: Load.memory; note: Words.ofMemory(Load.memoryUsed, Load.memoryTotal); aside: "Memory" }
        Column {
            id: most
            anchors.bottom: parent.bottom
            width: parent.width
            Repeater {
                model: widget.large ? Math.max(3, Math.min(8, 3 + (widget.rows - 4) * 2)) : 0
                Entry {
                    required property int index
                    readonly property var program: Programs.busiest[index] || null
                    width: most.width
                    text: program ? program.name : ""
                    value: !program ? "" : program.share < 0.01 ? "< 1 %" : Words.percent(program.share) + " %"
                }
            }
        }
    }
}
