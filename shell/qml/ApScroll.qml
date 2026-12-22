// A list that may be longer than its room, on the slides of a note (ApContent): what does not
// fit fades away at the edge it runs over, and a fine line at the side says how far it goes on.
//   ApScroll { width: 400; height: 300; Column { … } }
import QtQuick
import QtQuick.Effects

Item {
    id: scroll

    default property alias content: flick.flickableData
    /// How high what stands in it is
    property alias contentHeight: flick.contentHeight
    /// Room at the left for what reaches over the edge of the list (the ring of a face)
    property real reach: 0
    readonly property bool runs: flick.contentHeight > height + 1

    Item {
        id: shown
        anchors { fill: parent; leftMargin: -scroll.reach }
        layer.enabled: scroll.runs
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: edges
            // The mask as it is, not a threshold of it
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Flickable {
            id: flick
            anchors { fill: parent; leftMargin: scroll.reach }
            interactive: scroll.runs
            boundsBehavior: Flickable.StopAtBounds
        }
    }
    Item {
        id: edges
        visible: false
        anchors.fill: shown
        layer.enabled: scroll.runs
        Rectangle {
            id: mask
            readonly property real soft: Math.min(0.4, ApStyle.px(44) / Math.max(1, height))
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: flick.atYBeginning ? "#ffffffff" : "#00ffffff" }
                GradientStop { position: mask.soft; color: "#ffffffff" }
                GradientStop { position: 1 - mask.soft; color: "#ffffffff" }
                GradientStop { position: 1; color: flick.atYEnd ? "#ffffffff" : "#00ffffff" }
            }
        }
    }
    Rectangle {
        visible: scroll.runs
        x: parent.width + ApStyle.px(8)
        y: flick.visibleArea.yPosition * parent.height
        width: Math.max(2, ApStyle.px(2))
        height: flick.visibleArea.heightRatio * parent.height
        color: ApStyle.rule
        opacity: 0.45
    }
}
