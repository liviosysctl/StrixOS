// The frame around the picture, in one piece: as deep as the bar at the top (Bar stands on it), narrow at the
// other three sides, round in the four corners of the picture. It is cut from the dark sheet of every plate,
// and its inner edge lies in the light of the sky, as theirs does (Lit in StrixUI): bright where it looks at the
// sun or the moon of the picture. It lies on the picture (Background), under the windows, which keep clear of it.
// The dock and the answer to the volume keys come out of it (EdgePiece).
//   Frame { anchors.fill: parent; barred: true }
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root

    /// The bar stands on its upper side. Hidden, that side is as narrow as the others
    property bool barred: true

    /// How deep it is at the sides. While one plays, nothing stands around the game that is only to be seen (Play)
    property real deep: Play.framed ? Theme.space2 : 0
    /// And at the top
    property real head: root.barred ? Theme.barHeight : root.deep
    readonly property real round: Theme.radiusLg * root.deep / Theme.space2
    Behavior on deep { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Behavior on head { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Theme.surface
            strokeColor: "transparent"
            fillRule: ShapePath.OddEvenFill
            PathRectangle { width: root.width; height: root.height }
            PathRectangle { x: opening.x; y: opening.y; width: opening.width; height: opening.height; radius: root.round }
        }
    }
    Item {
        id: opening
        anchors { fill: parent; margins: root.deep; topMargin: root.head }
        Lit { turn: -1; radius: root.round; lies: 0; dust: 0; edge: 1.1; answers: false; opacity: root.deep / Theme.space2 }
    }
}
