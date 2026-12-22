// The ground of a slide of Aperture (ApSheet, ApDetail), as the investment slides have it: the
// cool lavender-grey with a light behind the drawing that falls off well before the corners, and
// a fine grain over it, so the fall shows no rings.
import QtQuick
import QtQuick.Shapes

Item {
    id: ground

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.GeometryRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: ground.width * 0.5
                centerY: ground.height * 0.435
                centerRadius: ground.width * 0.575
                focalX: centerX
                focalY: centerY
                GradientStop { position: 0; color: ApStyle.groundLight }
                GradientStop { position: 0.55; color: ApStyle.groundMid }
                GradientStop { position: 1; color: ApStyle.groundEdge }
            }
            PathRectangle { width: ground.width; height: ground.height }
        }
    }
    // The grain: one tile of noise laid side by side, pixel for pixel, one or two steps of grey:
    // it is not seen, it only breaks the edges between the steps of the fall
    Image {
        anchors.fill: parent
        source: "ApGrain.png"
        fillMode: Image.Tile
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignTop
        smooth: false
        opacity: 0.014
    }
}
