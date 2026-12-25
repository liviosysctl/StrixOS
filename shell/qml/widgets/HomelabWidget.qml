// The machines of the homelab as the Strix app watches them: how many answer, which one does not,
// and how full they are. Without an account of the app it says how to get there.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    Use { of: Machines; when: widget.live && !widget.preview }
    SystemClock { id: clock; enabled: widget.live; precision: SystemClock.Minutes }

    readonly property var example: ["Router", "Storage", "Mail", "Web", "Backup", "Media", "Git", "Monitor"].map((n, i) => ({ name: n, state: i === 4 ? "down" : "up", cpu: [0.04, 0.11, 0.02, 0.23, 0, 0.47, 0.08, 0.12][i], memory: 0.4, disk: 0.5, uptime: 1 }))
    // In the shelf nobody is asked: what is known already, or an example
    readonly property bool sample: preview && (Machines.state !== "ready" || Machines.watched.length === 0)
    readonly property bool ready: sample || Machines.state === "ready" && Machines.watched.length > 0
    readonly property var all: sample ? example : Machines.watched
    readonly property var down: all.filter(m => m.state === "down")
    readonly property int up: all.filter(m => m.state === "up").length
    readonly property string words: down.length === 1 ? down[0].name + " is down" : down.length > 1 ? down.length + " are down" : !sample && Machines.incidents.length > 0 ? Machines.incidents[0].title : "All of them answer"

    Account {
        visible: !widget.sample && (from === "signedout" || from === "absent" || from === "ready" && bare)
        from: Machines.state
        bare: Machines.watched.length === 0
        what: "The homelab"
        sign: "server"
        rest: "Nothing is watched"
        more: "No machine in the Strix app has a check yet."
        brief: widget.small
    }

    // Every machine as a mark: full while it answers, hollow with a stroke through it when it does not
    component Marks: Grid {
        id: marks
        property real side: 14
        columns: Math.max(1, Math.floor((width + spacing) / (side + spacing)))
        spacing: Theme.space1
        Repeater {
            model: widget.all
            Rectangle {
                id: mark
                required property var modelData
                readonly property bool bad: modelData.state === "down"
                width: marks.side
                height: marks.side
                radius: 3
                color: modelData.state === "up" ? Theme.alpha(Theme.text, over.hovered ? 1 : 0.6) : "transparent"
                border.width: 1
                border.color: bad ? Theme.error : modelData.state === "up" ? "transparent" : Theme.alpha(Theme.text, 0.5)
                Rectangle { visible: mark.bad; anchors.centerIn: parent; width: parent.width * 1.1; height: 1.5; rotation: -45; color: Theme.error; antialiasing: true }
                HoverHandler { id: over; onHoveredChanged: if (hovered) widget.pointed = mark.modelData; else if (widget.pointed === mark.modelData) widget.pointed = null }
            }
        }
    }
    property var pointed: null
    function told(m) { return m.name + (m.state === "down" ? ", down" : isNaN(m.cpu) ? "" : ", " + Words.percent(m.cpu) + " % busy") }

    Item {
        visible: widget.ready
        anchors.fill: parent
        Reading {
            id: head
            width: widget.cols > 3 ? (parent.width - Theme.space5) / 2 : parent.width
            caption: "Homelab"
            value: String(widget.up)
            unit: "of " + widget.all.length + " up"
        }
        Item {
            id: foot
            visible: widget.small || widget.wide
            anchors.bottom: parent.bottom
            width: widget.wide ? head.width : parent.width
            height: 16
            Icon { id: sign; visible: widget.down.length > 0 && !widget.pointed; size: 14; anchors.verticalCenter: parent.verticalCenter; name: "circle-alert"; color: Theme.error }
            Label { x: sign.visible ? 14 + Theme.space1 + 2 : 0; width: parent.width - x; elide: Text.ElideRight; text: widget.pointed ? widget.told(widget.pointed) : widget.words; textStyle: "caption"; color: widget.down.length > 0 || widget.pointed ? Theme.text : Theme.textMuted }
        }
        Marks {
            visible: widget.small || widget.wide
            side: 13
            y: foot.y - height - Theme.space3
            width: head.width
        }
        // Wide: beside them who does not answer and, after those, who works most
        Column {
            visible: widget.wide
            anchors { right: parent.right; bottom: parent.bottom }
            width: (parent.width - Theme.space5) / 2
            spacing: Theme.space2
            Repeater {
                model: widget.wide ? widget.all.slice().sort((a, b) => (b.state === "down") - (a.state === "down") || (b.cpu || 0) - (a.cpu || 0)).slice(0, 4) : []
                Entry {
                    required property var modelData
                    readonly property bool bad: modelData.state === "down"
                    width: parent.width
                    height: 27
                    text: modelData.name
                    value: bad ? "Down" : isNaN(modelData.cpu) ? "" : Words.percent(modelData.cpu) + " %"
                    valueColor: Theme.text
                    share: bad ? 0 : isNaN(modelData.cpu) ? NaN : modelData.cpu
                    iconName: bad ? "circle-alert" : ""
                    iconColor: Theme.error
                }
            }
        }
        // Tall and large: a line for each, with how busy it is and how full its disk
        Column {
            id: lines
            visible: widget.tall || widget.large
            readonly property bool both: widget.cols > 3
            anchors { top: head.bottom; topMargin: Theme.space3; bottom: parent.bottom }
            width: parent.width
            readonly property int most: Math.max(1, Math.floor((height - 20) / 24))
            Item {
                width: parent.width
                height: 20
                Label { text: "Machine"; textStyle: "micro"; color: Theme.textMuted }
                Label { visible: lines.both; x: parent.width - 132; width: 60; horizontalAlignment: Text.AlignRight; text: "Busy"; textStyle: "micro"; color: Theme.textMuted }
                Label { anchors.right: parent.right; width: 60; horizontalAlignment: Text.AlignRight; text: lines.both ? "Disk" : "Busy"; textStyle: "micro"; color: Theme.textMuted }
            }
            Repeater {
                model: widget.all.slice(0, widget.all.length > lines.most ? lines.most - 1 : lines.most)
                Item {
                    id: line
                    required property var modelData
                    readonly property bool bad: modelData.state === "down"
                    width: lines.width
                    height: 24
                    Rectangle { visible: lines.both; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 2; color: line.modelData.state === "up" ? Theme.text : "transparent"; border.width: 1; border.color: line.bad ? Theme.error : Theme.text }
                    Label { x: lines.both ? 16 : 0; width: parent.width - (lines.both ? 148 : line.bad ? 48 : 44) - x; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: line.modelData.name }
                    Label { visible: lines.both || line.bad; x: lines.both ? parent.width - 132 : parent.width - width; width: !lines.both ? 48 : line.bad ? 132 : 60; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; text: line.bad ? (lines.both ? "Does not answer" : "Down") : isNaN(line.modelData.cpu) ? "–" : Words.percent(line.modelData.cpu) + " %"; textStyle: "value"; color: line.bad ? Theme.text : Theme.textMuted }
                    Label { visible: !line.bad; anchors.right: parent.right; width: 60; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; readonly property real share: lines.both ? line.modelData.disk : line.modelData.cpu; text: isNaN(share) ? "–" : Words.percent(share) + " %"; textStyle: "value"; color: share > 0.85 ? Theme.text : Theme.textMuted }
                }
            }
            Label { visible: widget.all.length > lines.most; height: 24; text: "and " + (widget.all.length - lines.most + 1) + " more"; textStyle: "caption"; color: Theme.textMuted }
        }
        Label { visible: widget.large; anchors { right: parent.right; top: parent.top } width: parent.width / 2; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; text: widget.words; textStyle: "caption"; color: widget.down.length ? Theme.text : Theme.textMuted }
    }
}
