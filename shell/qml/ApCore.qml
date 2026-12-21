// A core of the staff as the diagrams draw it: a round body with its two handles and one eye,
// in the pen of ApStyle. The eye has the colour of the one who speaks.
//   ApCore { size: 30; eye: ApStyle.blue }
import QtQuick
import QtQuick.Shapes

Item {
    id: core

    property real size: 30
    property color eye: ApStyle.blue
    width: size
    height: size

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        // The handles, above and below
        ShapePath {
            strokeColor: ApStyle.draw; strokeWidth: ApStyle.pen; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: core.size / 2; centerY: core.size / 2; radiusX: core.size * 0.48; radiusY: core.size * 0.48; startAngle: 215; sweepAngle: 110 }
        }
        ShapePath {
            strokeColor: ApStyle.draw; strokeWidth: ApStyle.pen; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: core.size / 2; centerY: core.size / 2; radiusX: core.size * 0.48; radiusY: core.size * 0.48; startAngle: 35; sweepAngle: 110 }
        }
    }
    Rectangle {
        anchors.centerIn: parent
        width: core.size * 0.74; height: width; radius: width / 2
        color: ApStyle.paper
        border.width: ApStyle.pen; border.color: ApStyle.draw
        antialiasing: true
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.56; height: width; radius: width / 2
            color: ApStyle.paperDeep
            border.width: ApStyle.pen; border.color: ApStyle.draw
            antialiasing: true
            Rectangle { anchors.centerIn: parent; width: parent.width * 0.46; height: width; radius: width / 2; color: core.eye; antialiasing: true }
        }
    }
}
