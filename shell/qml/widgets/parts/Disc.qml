// A record, engraved: what stands for music where there is no cover.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    property color color: Theme.text

    implicitWidth: 136
    implicitHeight: 136

    readonly property real side: Math.min(width, height)
    Repeater {
        // The rim, the grooves with the breaks between the tracks, the label and its hole
        model: [1, 0.93, 0.9, 0.87, 0.84, 0.76, 0.73, 0.7, 0.67, 0.64, 0.56, 0.53, 0.5, 0.47, 0.34, 0.05]
        Rectangle {
            required property real modelData
            anchors.centerIn: parent
            width: Math.round(root.side * modelData / 2) * 2
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Theme.alpha(root.color, modelData === 1 || modelData < 0.4 ? 0.6 : 0.2)
            antialiasing: true
        }
    }
    // The light on it: two arcs, where an engraver would leave the paper white
    Shape {
        anchors.centerIn: parent
        width: root.side
        height: root.side
        preferredRendererType: Shape.CurveRenderer
        component Gleam: ShapePath {
            property real from: 0
            property real out: 0.8
            strokeColor: Theme.alpha(root.color, 0.55)
            strokeWidth: 1
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: root.side / 2; centerY: root.side / 2; radiusX: root.side / 2 * out; radiusY: radiusX; startAngle: from; sweepAngle: 26 }
        }
        Gleam { from: -62; out: 0.885 }
        Gleam { from: -60; out: 0.715 }
        Gleam { from: -58; out: 0.515 }
        Gleam { from: 118; out: 0.885 }
        Gleam { from: 120; out: 0.715 }
        Gleam { from: 122; out: 0.515 }
    }
}
