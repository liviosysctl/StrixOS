// The cup of staying awake, in the line of the other symbols (the cup of Icon, StrixUI): empty while the
// desktop may rest. Switched on it fills, steams for a moment and then stands there full, with the steam
// still; switched off it empties. At rest nothing of it is drawn again.
//   Cup { full: root.awake; color: chip.symbolInk; hovered: chip.hovered }
import QtQuick
import Strix

Item {
    id: root

    property bool full: false
    property int size: Theme.icon
    property color color: Theme.textMuted
    /// The pointer is over what holds it: it takes the colour of the picture and lifts a little, as the symbols do
    property bool hovered: false

    /// How far it is filled, 0 to 1
    property real level: root.full ? 1 : 0
    Behavior on level { id: pour; NumberAnimation { duration: Theme.durReveal; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    /// Fills or empties once more, for whom did not see it
    function again() {
        pour.enabled = false
        root.level = root.full ? 0 : 1
        pour.enabled = true
        root.level = Qt.binding(() => root.full ? 1 : 0)
    }

    readonly property color ink: root.hovered ? Theme.accentText : root.color

    implicitWidth: root.size
    implicitHeight: root.size

    onHoveredChanged: if (root.hovered && !Theme.reducedMotion) lift.restart()
    SequentialAnimation {
        id: lift
        NumberAnimation { target: cup; property: "y"; to: -2.5; duration: Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: cup; property: "y"; to: 0; duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring }
    }

    Item {
        id: cup
        width: root.size
        height: root.size

        Icon {
            id: line
            name: "coffee"
            size: root.size
            color: root.ink
            // Hot once there is something in it
            active: root.level > 0.5
        }

        // What is in it: the inside of the cup, up to the level. The cup stands from 3 to 17 and from 8 to
        // 21 on the grid of 24, and its bottom is round by 4
        Item {
            readonly property real unit: root.size / 24
            /// Between the line and what is in it stays as much as the line is wide
            readonly property real gap: 1.5 * line.stroke
            readonly property real deep: 13 * unit - 2 * gap
            x: 3 * unit + gap
            y: 8 * unit + gap + deep * (1 - root.level)
            width: 14 * unit - 2 * gap
            height: deep * root.level
            visible: root.level > 0
            clip: true
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: parent.deep
                bottomLeftRadius: Math.max(0, 4 * parent.unit - parent.gap)
                bottomRightRadius: bottomLeftRadius
                color: root.ink
                Behavior on color { ColorAnimation { duration: Theme.durFast } }
            }
        }
    }
}
