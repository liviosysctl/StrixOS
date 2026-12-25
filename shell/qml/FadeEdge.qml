// Shows that a list goes on: its rows fade towards the edge that hides more of them, below or above,
// and stand clear at its beginning and its end.
//   ListView { id: rows; clip: true }
//   FadeEdge { flick: rows }
import QtQuick
import QtQuick.Effects
import Strix

Item {
    id: root

    required property Flickable flick
    readonly property bool below: flick.contentY + flick.height < flick.originY + flick.contentHeight - 1
    /// Where it stands of itself, if that is not its beginning: what begins there is not faded
    property real rest: flick.originY
    readonly property bool above: flick.contentY > flick.originY + 1 && Math.abs(flick.contentY - rest) > 1
    readonly property bool needed: below || above

    // What the list is seen through, drawn only while there is something to hide
    visible: false
    width: flick.width
    height: flick.height
    layer.enabled: needed
    readonly property real share: Math.min(0.5, Theme.space6 / Math.max(1, height))
    Rectangle {
        anchors.fill: parent
        // look: gradient because it is a mask nobody sees: rows fade where the list goes on
        gradient: Gradient {
            GradientStop { position: 0; color: root.above ? "transparent" : "white" }
            GradientStop { position: root.share; color: "white" }
            GradientStop { position: 1 - root.share; color: "white" }
            GradientStop { position: 1; color: root.below ? "transparent" : "white" }
        }
    }

    Component { id: mask; MultiEffect { maskEnabled: true; maskSource: root; maskThresholdMin: 0.5; maskSpreadAtMin: 1 } }
    Binding { target: root.flick.layer; property: "effect"; value: mask }
    Binding { target: root.flick.layer; property: "enabled"; value: root.needed }
}
