// The dart of GLaDOS's pointer, drawn with its tip on (0, 0): a small dark housing with her eye
// in it, the amber lamp in a dark ring, a light rim and a soft shadow, so it is seen on the
// pale slide and on a dark desktop alike. ApCursor moves it on the sheet, GladosCursor on the
// desktop. `unit` is one unit of the sheet in pixels, `dip` its size while pressed, `lit` its
// lamp brighter while pressed.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: dart
    property real unit: 1
    property real dip: 1
    property bool lit: false
    property color tint: ApStyle.eye("glados")
    function m(n) { return n * unit }

    Item {
        id: drawn
        // Room for the rim and the shadow around it; the tip is at (pad, pad)
        readonly property real pad: dart.m(8)
        x: -pad
        y: -pad
        width: dart.m(24) + 2 * pad
        height: width
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: 0.30
            shadowBlur: 0.5
            blurMax: Math.max(4, Math.round(dart.m(4)))
            shadowVerticalOffset: dart.m(1.5)
        }

        Item {
            x: drawn.pad
            y: drawn.pad
            scale: dart.dip
            transformOrigin: Item.TopLeft
            // The tip, its two wings and the notch between them, the same on both sides of the
            // way it points, the corners a little round. The rim is the same path stroked wider
            // in the light of the slide's frame, so that 1.5 units of it stand outside the body
            Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: ApStyle.glass
                    strokeWidth: dart.m(3)
                    joinStyle: ShapePath.RoundJoin
                    fillColor: ApStyle.glass
                    startX: 0; startY: 0
                    PathLine { x: dart.m(6); y: dart.m(21) }
                    PathLine { x: dart.m(11); y: dart.m(11) }
                    PathLine { x: dart.m(21); y: dart.m(6) }
                    PathLine { x: 0; y: 0 }
                }
                ShapePath {
                    strokeColor: ApStyle.smokeTop
                    strokeWidth: dart.m(1.5)
                    joinStyle: ShapePath.RoundJoin
                    fillColor: ApStyle.smokeTop
                    startX: 0; startY: 0
                    PathLine { x: dart.m(6); y: dart.m(21) }
                    PathLine { x: dart.m(11); y: dart.m(11) }
                    PathLine { x: dart.m(21); y: dart.m(6) }
                    PathLine { x: 0; y: 0 }
                }
            }
            // Her eye: the dark ring and the amber lamp in it, no glow
            Rectangle {
                x: dart.m(7.5) - width / 2
                y: dart.m(7.5) - height / 2
                width: dart.m(7)
                height: width
                radius: width / 2
                color: "#3a3f46"
                Rectangle {
                    anchors.centerIn: parent
                    width: dart.m(3.8)
                    height: width
                    radius: width / 2
                    color: dart.lit ? "#ffd36a" : dart.tint
                }
            }
        }
    }
}
