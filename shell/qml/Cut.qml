// A plate with two corners cut off, the upper left and the lower right: the shape of the layout
// "cut" (Look), for the rail and the cards of Desktop 0. Provisional, a form of our own.
//   Cut { width: 200; height: 80; fill: Theme.surface; line: Theme.border }
import QtQuick
import QtQuick.Shapes

Shape {
    id: root

    property real corner: 10
    property color fill: "transparent"
    property color line: "transparent"
    property real lineWidth: 1

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: root.line
        strokeWidth: root.lineWidth
        fillColor: root.fill
        joinStyle: ShapePath.MiterJoin
        startX: root.corner
        startY: 0
        PathLine { x: root.width; y: 0 }
        PathLine { x: root.width; y: root.height - root.corner }
        PathLine { x: root.width - root.corner; y: root.height }
        PathLine { x: 0; y: root.height }
        PathLine { x: 0; y: root.corner }
        PathLine { x: root.corner; y: 0 }
    }
}
