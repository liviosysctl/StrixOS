// The place of a figure in three dimensions while it is still coming: a pale plate on the slide
// (or a disc, for a figure that hangs: GLaDOS, a core) with the mark of the house faint in its
// middle, as the screens of the test chambers show it while they wait, and a band of light that
// runs slowly across it. The sheet comes down with these alone, so the slide moves without a
// stall; the figures are loaded one after the other once it stands (ApStage.wave) and come in
// over their ghost, which then fades.
import QtQuick
import QtQuick.Shapes
import Aperture

Item {
    id: ghost
    /// The figure should be there and is not yet
    property bool waiting: false
    /// A disc instead of a plate
    property bool round: false
    visible: opacity > 0.01
    opacity: waiting ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: ApStyle.ms(260); easing.type: Easing.OutCubic } }

    Rectangle {
        id: plate
        anchors.centerIn: parent
        width: ghost.round ? Math.min(ghost.width, ghost.height) * 0.62 : ghost.width
        height: ghost.round ? width : ghost.height
        radius: ghost.round ? width / 2 : 0
        color: ApStyle.alpha(ApStyle.ink, 0.045)
        clip: true
        // A disc breathes instead: the band would show past its round edge
        SequentialAnimation on opacity {
            running: ghost.visible && ghost.round && !ApStyle.calm
            alwaysRunToEnd: true
            loops: Animation.Infinite
            NumberAnimation { to: 0.45; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
        // The mark of the house, faint, a third of the plate at most
        Shape {
            readonly property real drawn: Math.min(ApStyle.px(56), Math.min(plate.width, plate.height) * 0.34)
            x: (plate.width - drawn) / 2
            y: (plate.height - drawn) / 2
            width: 24
            height: 24
            scale: drawn / 24
            transformOrigin: Item.TopLeft
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillColor: ApStyle.alpha(ApStyle.ink, 0.1)
                fillRule: ShapePath.WindingFill
                PathSvg { path: Pictograms.path("aperture") }
            }
        }
        Rectangle {
            id: band
            visible: !ghost.round && !ApStyle.calm
            width: plate.width * 0.45
            height: plate.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0) }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.45) }
                GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
            }
            NumberAnimation on x {
                running: ghost.visible && !ghost.round && !ApStyle.calm
                loops: Animation.Infinite
                from: -band.width
                to: plate.width
                duration: 1400
                easing.type: Easing.InOutSine
            }
        }
    }
}
