// How much room is left on the disks: all of them, or the one that was chosen. A press on one opens
// what takes the room on it.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "read/words.js" as Words

DeskWidget {
    id: widget

    /// Where it is mounted ("/data"), or "" for all of them
    property string disk: ""

    opens: "Open what takes the room"
    onOpened: open(shown.length > 0 ? shown[0].path : "/")
    /// Settings › Storage at that disk (SettingsStorage)
    function open(path) { Quickshell.execDetached(["strix-settings", "storage", path === "/" ? "disk" : "disk:" + path]) }

    Use { of: Disks; when: widget.live }
    readonly property var list: disk !== "" ? Disks.list.filter(d => d.path === disk) : Disks.list
    readonly property int most: small ? 1 : wide ? (cols > 3 ? 2 : 1) : Math.max(1, Math.floor((height - 32 + Theme.space5) / (120 + Theme.space5)))
    readonly property var shown: list.slice(0, most)
    readonly property int across: wide ? Math.max(1, shown.length) : 1

    Nothing { visible: widget.disk !== "" && Disks.list.length > 0 && widget.list.length === 0; iconName: "hard-drive"; title: "Not connected"; text: "The disk at " + widget.disk + " is not there."; action: widget.small ? "" : "Choose another"; onTriggered: widget.setup() }

    Grid {
        id: places
        anchors.fill: parent
        // The disk a press is nearest to, up to the edge of the plate
        TapHandler {
            enabled: widget.answers && widget.shown.length > 1
            margin: widget.padding
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: point => {
                const one = places.children[0], at = widget.across > 1 ? point.position.x / (one.width + Theme.space5) : point.position.y / (one.height + Theme.space5)
                widget.open(widget.shown[Math.max(0, Math.min(widget.shown.length - 1, Math.floor(at)))].path)
            }
        }
        columns: widget.across
        columnSpacing: Theme.space5
        rowSpacing: Theme.space5
        Repeater {
            model: widget.shown
            Item {
                id: place
                required property var modelData
                readonly property var free: Words.amount(modelData.free)
                width: (parent.width - (widget.across - 1) * Theme.space5) / widget.across
                height: widget.wide || widget.small ? parent.height : Math.max(120, Math.min(152, (parent.height - (widget.shown.length - 1) * Theme.space5) / widget.shown.length))
                Reading { width: parent.width; caption: place.modelData.name; detail: widget.cols > 2 && widget.across === 1 && place.modelData.path !== "/" ? place.modelData.path : ""; value: place.free[0]; unit: place.free[1] + " free" }
                Store {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    value: place.modelData.used / place.modelData.size
                    note: value >= high ? "Nearly full" : Words.of(place.modelData.used, place.modelData.size)
                }
            }
        }
    }
}
