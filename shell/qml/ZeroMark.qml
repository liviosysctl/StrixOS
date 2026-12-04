// The mark of Desktop 0 in the bar, left of the dots of the desktops: a ring around a core. On
// Desktop 0 the core fills and a point circles the ring. A form of our own.
import QtQuick
import Strix

Chip {
    id: root

    /// Desktop 0 is the one in front
    property bool active: false
    on: active

    Item {
        width: 14
        height: 14
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: root.symbolInk
            Behavior on border.color { ColorAnimation { duration: Theme.durFast } }
        }
        Rectangle {
            anchors.centerIn: parent
            width: root.active ? 6 : 2
            height: width
            radius: width / 2
            color: root.symbolInk
            Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSpring } }
        }
        Item {
            anchors.fill: parent
            opacity: root.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
            RotationAnimator on rotation {
                // Not while the desk rests (Desks): the ring stops where it began
                running: root.active && !Theme.reducedMotion && !Desks.resting
                alwaysRunToEnd: true
                from: 0
                to: 360
                duration: 4 * Theme.durLoop
                loops: Animation.Infinite
            }
            Rectangle {
                x: parent.width / 2 - 2
                y: -3
                width: 4
                height: 4
                radius: 2
                color: Theme.focus
            }
        }
    }
}
