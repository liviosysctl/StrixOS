// A tile of a sign of the test chambers, on the slide of Aperture: a square with a pictogram of
// the design system (Pictograms), a symbol (Symbols) or a figure on it. As the chamber signs
// light what applies and leave the rest dim, its lamps are told apart by form before colour:
//   lit    a pale plate with a fine line, the drawing dark: it applies
//   plain  a fine dark line around it, the drawing dark: it is there and waits for you
//   off    no plate, a faint line, the drawing faint: it does not apply
//   alert  an orange plate, the drawing dark: it needs you
//   now    a blue plate, the drawing pale: it is happening now
//   done   a slate plate, the drawing pale: it is done (only for a moment, before it goes)
//   ApIcon { pictogram: "development"; lamp: "lit" }   ApIcon { text: "3"; lamp: "plain" }
import QtQuick
import QtQuick.Shapes
import Aperture

Rectangle {
    id: tile

    property string pictogram: ""
    property string symbol: ""
    property string text: ""
    property string lamp: "plain"
    property real size: ApStyle.px(24)

    readonly property color drawing: lamp === "done" || lamp === "now" ? ApStyle.paper : lamp === "off" ? ApStyle.alpha(ApStyle.ink, 0.4) : ApStyle.ink

    width: size
    height: size
    color: lamp === "lit" ? ApStyle.plate : lamp === "alert" ? ApStyle.orange : lamp === "now" ? ApStyle.blue : lamp === "done" ? ApStyle.slate
        : lamp === "plain" ? ApStyle.alpha(ApStyle.plate, 0.5) : "transparent"
    border.width: lamp === "alert" || lamp === "done" || lamp === "now" ? 0 : ApStyle.line
    border.color: lamp === "plain" ? ApStyle.alpha(ApStyle.ink, 0.7) : lamp === "off" ? ApStyle.alpha(ApStyle.ink, 0.2) : ApStyle.hair
    Behavior on color { ColorAnimation { duration: ApStyle.ms(160) } }

    // A pictogram takes five eighths of the tile, as on the signs
    Shape {
        visible: tile.pictogram !== ""
        readonly property real drawn: tile.size * 0.625
        x: (tile.size - drawn) / 2
        y: x
        width: 24
        height: 24
        scale: drawn / 24
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillColor: tile.drawing
            fillRule: ShapePath.WindingFill
            PathSvg { path: Pictograms.path(tile.pictogram) }
        }
    }
    Symbol {
        visible: tile.symbol !== "" && tile.pictogram === ""
        anchors.centerIn: parent
        name: tile.symbol
        size: Math.round(tile.size * 0.62)
        stroke: Math.max(1.4, tile.size / 13)
        color: tile.drawing
    }
    ApText {
        visible: tile.text !== "" && tile.pictogram === "" && tile.symbol === ""
        anchors.centerIn: parent
        kind: "code"
        size: Math.max(10, tile.size / ApStyle.u * 0.62)
        font.weight: Font.Bold
        elide: Text.ElideNone
        color: tile.drawing
        text: tile.text
    }
}
