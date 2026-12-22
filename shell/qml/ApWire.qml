// A leader as the investment slides draw it: a fine line from the words to a dot on what they
// are about, in level and upright runs. It drops first and then runs level, or with `across`
// the other way round; with `elbowAt` it drops to that height, runs level there and drops on.
//   ApWire { from: Qt.point(0, 20); to: Qt.point(80, 60); across: true }
import QtQuick

Item {
    id: wire

    property point from
    property point to
    property bool across: false
    property real elbowAt: to.y
    readonly property var corners: across ? [from, Qt.point(to.x, from.y), to]
        : [from, Qt.point(from.x, elbowAt), Qt.point(to.x, elbowAt), to]

    Repeater {
        model: wire.corners.length - 1
        Rectangle {
            required property int index
            readonly property point a: wire.corners[index] || wire.to
            readonly property point b: wire.corners[index + 1] || wire.to
            readonly property bool level: Math.abs(a.y - b.y) < Math.abs(a.x - b.x)
            // A run reaches over its ends by half its width, so that a corner is whole
            readonly property real half: ApStyle.leader / 2
            visible: Math.abs(a.x - b.x) + Math.abs(a.y - b.y) > 0.5
            x: Math.min(a.x, b.x) - half
            y: Math.min(a.y, b.y) - half
            width: (level ? Math.abs(a.x - b.x) : 0) + ApStyle.leader
            height: (level ? 0 : Math.abs(a.y - b.y)) + ApStyle.leader
            antialiasing: true
            color: ApStyle.rule
        }
    }
    Rectangle {
        x: wire.to.x - width / 2
        y: wire.to.y - height / 2
        width: ApStyle.dot
        height: width
        radius: width / 2
        antialiasing: true
        color: ApStyle.rule
    }
}
