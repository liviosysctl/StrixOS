// The programs that take the most of the processor, or hold the most memory, right now.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    /// "processor" or "memory"
    property string by: "processor"

    opens: "Open the system monitor"
    onOpened: Quickshell.execDetached(["uwsm", "app", "--", "strix-monitor"])

    Use { of: Programs; when: widget.live }
    Use { of: Load; when: widget.live }
    readonly property bool memory: by === "memory"
    readonly property var list: memory ? Programs.largest : Programs.busiest
    readonly property var first: list[0] || null
    // Of many cores one program seldom takes a tenth: under that, one place after the point
    function part(share) { return share >= 0.1 ? Words.percent(share) : (100 * share).toFixed(1) }
    function value(p) { return memory ? Words.memory(p.memory) : part(p.share) + " %" }
    // Lines are as long as their share of the first one, so the small ones can be told apart
    function share(p) { return memory ? p.memory / Math.max(1, first.memory) : p.share / Math.max(0.0001, first.share) }

    // Small: the one that takes the most
    Item {
        visible: widget.small
        anchors.fill: parent
        readonly property var figure: !widget.first ? ["–", ""] : widget.memory ? Words.amount(widget.first.memory) : [widget.part(widget.first.share), "%"]
        Reading { width: parent.width; caption: widget.memory ? "Most memory" : "Busiest"; value: parent.figure[0]; unit: parent.figure[1] }
        Column {
            anchors.bottom: parent.bottom
            width: parent.width
            WaitCells { width: Theme.icon; visible: running; running: !widget.first && widget.small && widget.live }
            Label { visible: !!widget.first; width: parent.width; elide: Text.ElideRight; text: widget.first ? widget.first.name : ""; textStyle: "heading" }
            Label { width: parent.width; elide: Text.ElideRight; text: widget.list.length > 1 ? "then " + widget.list[1].name : ""; textStyle: "caption"; color: Theme.textMuted }
        }
    }
    Item {
        visible: !widget.small
        anchors.fill: parent
        Label { id: head; text: widget.memory ? "Most memory" : "Busiest programs"; textStyle: "caption"; color: Theme.textMuted }
        Label { anchors.right: parent.right; visible: !widget.tall; text: widget.memory ? Words.percent(Load.memory) + " % in use" : Words.percent(Load.load) + " % busy"; textStyle: "caption"; color: Theme.textMuted }
        Column {
            id: lines
            anchors { top: head.bottom; topMargin: Theme.space2; bottom: parent.bottom }
            width: parent.width
            readonly property int most: Math.max(1, Math.floor((height + 4) / (widget.wide ? 28 : 32)))
            spacing: widget.wide ? 4 : (height - most * 28) / Math.max(1, most - 1)
            Repeater {
                model: lines.most
                Entry {
                    required property int index
                    readonly property var program: widget.list[index] || null
                    width: lines.width
                    height: widget.wide ? 24 : 28
                    text: program ? program.name : ""
                    value: program ? widget.value(program) : ""
                    valueColor: Theme.text
                    share: program ? widget.share(program) : NaN
                }
            }
        }
        Sweep { visible: widget.list.length === 0 && widget.live && !widget.small; anchors.fill: lines; rows: lines.most; row: Math.round(height / rows); lines: false }
    }
}
