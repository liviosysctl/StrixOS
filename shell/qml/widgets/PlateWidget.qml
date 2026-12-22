// The label beside the picture, as in a museum: what the plate behind the desktop shows and who made
// it; with room, the other plates of its album to hang instead.
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read

DeskWidget {
    id: widget

    Use { of: Plates; when: widget.live }
    readonly property var plate: Theme.aboutPlate
    readonly property var album: Theme.albums[Theme.album] || null
    readonly property var plates: album ? album.plates : []
    readonly property int at: plate ? plates.findIndex(p => p.id === plate.id) : -1
    readonly property bool changes: !!Plates.said

    component Words_: Column {
        spacing: 2
        Label { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: widget.tall ? 4 : widget.large ? 1 : 3; elide: Text.ElideRight; text: widget.plate ? widget.plate.title : Theme.about.name; textStyle: widget.large ? "title-lg" : "title"; font.italic: true }
        Label { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: widget.plate ? widget.plate.short : ""; textStyle: "caption"; color: Theme.textMuted }
    }
    component Ways: Row {
        spacing: Theme.space1
        visible: widget.changes
        Act { iconName: "refresh-cw"; what: "Another plate"; onClicked: Plates.call("next") }
        Act { iconName: Plates.kept ? "lock" : ""; sign: Plates.kept ? "" : "lock-open"; what: Plates.kept ? "Let it change again" : "Keep this plate"; onClicked: Plates.call("keep", { keep: !Plates.kept }) }
    }
    component Hung: Item {
        id: hung
        required property var modelData
        readonly property bool here: !!widget.plate && widget.plate.id === modelData.id
        Accessible.role: Accessible.Button
        Accessible.name: modelData.title
        Accessible.onPressAction: hang()
        function hang() { if (!here) Plates.call("plate", { album: Theme.album, plate: modelData.id }) }
        Picture { anchors.fill: parent; radius: Theme.radiusSm; source: Theme.plateFile(Theme.album, hung.modelData.id) }
        Rectangle { anchors { fill: parent; margins: -2 } radius: Theme.radiusSm + 2; color: "transparent"; border.width: hung.here ? 2 : 1; border.color: hung.here ? Theme.text : Theme.alpha(Theme.text, over.hovered ? 0.6 : 0); Behavior on border.color { ColorAnimation { duration: Theme.durFast } } }
        HoverHandler { id: over; enabled: widget.changes && !hung.here; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: widget.changes; onTapped: hung.hang() }
        ToolTip { visible: over.hovered; text: hung.modelData.title + ", " + hung.modelData.short }
    }

    // Small, wide and tall: the label, the album at the foot
    Item {
        visible: !widget.large
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        height: parent.height
        Words_ { width: parent.width; y: -4 }
        Label { visible: !widget.changes || widget.small; anchors.bottom: parent.bottom; width: parent.width; elide: Text.ElideRight; text: (widget.album ? widget.album.name : "") + (widget.at >= 0 ? ", " + (widget.at + 1) + " of " + widget.plates.length : ""); textStyle: "caption"; color: Theme.textMuted }
        Ways { x: -Theme.space2; anchors { bottom: parent.bottom; bottomMargin: -Theme.space2 } opacity: widget.small ? 0 : 1; enabled: !widget.small }
    }
    Grid {
        id: wall
        visible: !widget.small
        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: widget.tall && widget.changes ? 38 : 0 }
        width: widget.wide ? (parent.width - Theme.space5) / 2 : parent.width
        readonly property int across: widget.wide ? 2 : widget.tall ? 2 : 3
        readonly property real side: (width - (across - 1) * Theme.space2) / across
        readonly property real room: widget.wide ? parent.height : parent.height - (widget.tall ? 128 + 38 : 72)
        // As many lines as the album needs, while a plate stays high enough to be seen
        readonly property int lines: widget.wide ? 2 : Math.max(1, Math.min(Math.ceil(widget.plates.length / across), Math.floor((room + Theme.space2) / (44 + Theme.space2))))
        readonly property real high: Math.min(side, (room - (lines - 1) * Theme.space2) / lines)
        columns: across
        spacing: Theme.space2
        Repeater {
            // From the plate that hangs on, so its neighbours are always there
            model: {
                const n = wall.across * wall.lines, all = widget.plates
                if (widget.small) return []
                if (all.length <= n) return all
                const from = Math.max(0, Math.min(all.length - n, widget.at - Math.floor(n / 2)))
                return all.slice(from, from + n)
            }
            Hung { width: wall.side; height: wall.high }
        }
    }
    Item {
        visible: widget.large
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 64
        Words_ { width: parent.width - 72; y: -4 }
        Ways { anchors.right: parent.right; anchors.rightMargin: -Theme.space2; y: -4 }
    }
}
