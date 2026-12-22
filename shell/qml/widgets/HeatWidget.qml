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

    // Small and wide begin with the warmest one
    Item {
        visible: !!widget.lead
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: widget.tall || widget.large ? 132 : parent.height
        Reading { width: parent.width; caption: widget.lead ? widget.lead.name : ""; value: widget.lead ? String(Math.round(widget.lead.heat)) : ""; unit: "°C" }
        Store {
            anchors.bottom: parent.bottom
            width: parent.width
            value: widget.lead ? widget.share(widget.lead) : 0
            high: 1
            note: widget.hot ? "Too warm" : "The warmest"
            aside: widget.lead && !widget.small ? "Limit " + widget.lead.high + " °C" : ""
        }
    }
    // The others, each as a line as long as it is warm
    Column {
        id: lines
        visible: !!widget.lead && !widget.small
        anchors { right: parent.right; bottom: parent.bottom }
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        readonly property var shown: Sensors.list.filter(p => p !== widget.lead).slice(0, widget.wide ? 4 : 5)
        spacing: widget.wide ? 9 : Math.min(20, (widget.height - 32 - 132 - 24 - 27 * shown.length) / Math.max(1, shown.length - 1))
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
