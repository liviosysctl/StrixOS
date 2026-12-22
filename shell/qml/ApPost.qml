// The leader from a machine of the building to the note about it, in two pieces, up or down and
// then across, solid or dotted: thin and in the slate of the ink, as the slides draw theirs.
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: lead

    property point from
    property rect to
    property color color: ApStyle.rule
    property bool dotted: false
    readonly property var path: Grid.leader({ x: from.x, y: from.y }, { x: to.x, y: to.y, width: to.width, height: to.height })
    readonly property real dot: Math.max(1, Math.round(2 * ApStyle.u))
    Repeater {
        model: lead.dotted ? 0 : 2
        Rectangle {
            required property int index
            readonly property var a: index === 0 ? lead.from : lead.path.corner
            readonly property var b: index === 0 ? lead.path.corner : lead.path.end
            x: Math.min(a.x, b.x) - (a.x === b.x ? width / 2 : 0)
            y: Math.min(a.y, b.y) - (a.y === b.y ? height / 2 : 0)
            width: a.x === b.x ? ApStyle.leader : Math.abs(b.x - a.x)
            height: a.y === b.y ? ApStyle.leader : Math.abs(b.y - a.y)
            antialiasing: true
            color: lead.color
        }
    }
    // Dotted: a dot every three of its widths along both pieces
    readonly property real up: Math.abs(path.corner.y - from.y)
    readonly property real across: Math.abs(path.end.x - path.corner.x)
    Repeater {
        model: lead.dotted ? Math.floor((lead.up + lead.across) / (3 * lead.dot)) : 0
        Rectangle {
            required property int index
            readonly property real at: index * 3 * lead.dot
            readonly property bool first: at < lead.up
            x: (first ? lead.from.x : lead.path.corner.x + Math.sign(lead.path.end.x - lead.path.corner.x) * (at - lead.up)) - width / 2
            y: (first ? lead.from.y + Math.sign(lead.path.corner.y - lead.from.y) * at : lead.path.corner.y) - height / 2
            width: lead.dot; height: lead.dot
            color: lead.color
        }
    }
}
