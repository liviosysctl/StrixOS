// The mark of Aperture Laboratories, as every investment slide carries it: the ring of eight
// blades and the two lines of type, in the slate of the bezel. It is the mark of Livio's own
// Portal 2, traced by ApertureAssets/type.sh into one path (ApStyle.mark), so it is sharp at
// every size and takes any colour. Without the game it is typeset from the free parts of StrixOS:
// the ring of the design system and the word in the bold face.
//   ApMark { height: ApStyle.px(64); color: ApStyle.slate }
import QtQuick
import QtQuick.Shapes
import Aperture

Item {
    id: mark

    property color color: ApStyle.slate
    /// The mark of the game is there
    readonly property bool own: ApStyle.mark !== null

    implicitHeight: ApStyle.px(64)
    implicitWidth: own ? height * ApStyle.mark.width / ApStyle.mark.height : typeset.implicitWidth

    Shape {
        visible: mark.own
        width: mark.own ? ApStyle.mark.width : 1
        height: mark.own ? ApStyle.mark.height : 1
        scale: mark.height / height
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillColor: mark.color
            fillRule: ShapePath.OddEvenFill
            PathSvg { path: mark.own ? ApStyle.mark.path : "" }
        }
    }
    // Without the game: the ring and the word, set from the parts StrixOS ships
    Row {
        id: typeset
        visible: !mark.own
        anchors.verticalCenter: parent.verticalCenter
        spacing: ApStyle.px(8)
        // The ring of the design system's pictogram, as large as the two lines of the word
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: mark.height
            height: width
            Shape {
                width: 24
                height: 24
                scale: mark.height / 24
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"
                    fillColor: mark.color
                    fillRule: ShapePath.OddEvenFill
                    PathSvg { path: Pictograms.path("aperture") }
                }
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: -ApStyle.px(2)
            ApText { kind: "display"; size: mark.height / ApStyle.u * 0.56; color: mark.color; elide: Text.ElideNone; text: "APERTURE" }
            ApText { kind: "label"; size: mark.height / ApStyle.u * 0.19; color: mark.color; font.letterSpacing: mark.height * 0.13; elide: Text.ElideNone; text: "Laboratories" }
        }
    }
}
