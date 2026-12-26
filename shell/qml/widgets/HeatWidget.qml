// How warm it is inside: the warmest part first, against where it would be too warm.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read

DeskWidget {
    id: widget

    Use { of: Sensors; when: widget.live }
    /// The part nearest to its limit: a disk at 70 degrees matters more than a processor at 75
    readonly property var worst: Sensors.list.slice().sort((a, b) => b.heat / b.high - a.heat / a.high)[0] || null
    readonly property var warmest: Sensors.list[0] || null
    readonly property bool hot: !!worst && worst.heat >= worst.high
    readonly property var lead: hot ? worst : warmest
    // From a cool room to the limit
    function share(part) { return Math.max(0.02, Math.min(1, (part.heat - 20) / (part.high - 20))) }

    Nothing { visible: !widget.lead; iconName: "thermometer"; title: Sensors.looked ? "No sensor answers" : ""; text: Sensors.looked ? "This machine tells no temperatures." : "" }

    // The warmest one, on a scale from a cool room to its limit
    Round {
        visible: !!widget.lead
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: widget.tall || widget.large ? 142 : parent.height
        caption: widget.lead ? widget.lead.name : ""
        detail: widget.lead && widget.large ? "Limit " + widget.lead.high + " °C" : ""
        value: widget.lead ? widget.share(widget.lead) : NaN
        figure: widget.lead ? Math.round(widget.lead.heat) + "°" : ""
        label: widget.hot ? "Too warm" : "Warmest"
    }
    // The others, each with a measure as long as it is warm
    Column {
        id: lines
        visible: !!widget.lead && !widget.small
        anchors { right: parent.right; bottom: parent.bottom }
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        readonly property var shown: Sensors.list.filter(p => p !== widget.lead).slice(0, widget.wide ? 4 : 5)
        spacing: widget.wide ? 9 : Math.min(20, (widget.height - 32 - 142 - 24 - 27 * shown.length) / Math.max(1, shown.length - 1))
        Repeater {
            model: lines.shown
            Entry {
                required property var modelData
                width: lines.width
                height: 27
                text: modelData.name
                value: Math.round(modelData.heat) + " °C"
                valueColor: Theme.text
                share: widget.share(modelData)
                iconName: modelData.heat >= modelData.high ? "triangle-alert" : ""
                iconColor: Theme.warning
            }
        }
    }
}
