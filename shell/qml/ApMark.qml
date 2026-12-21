// The mark of Aperture Laboratories, as every investment slide carries it top left: the ring of
// eight blades and the two lines of type, in the slate of the bezel. It is the mark the chamber
// signs of Livio's own Portal 2 carry, where ApertureAssets/type.sh took it from (ApStyle); the
// game keeps it light on grey, so its light is turned here into ink of the colour asked for.
// Without the game it is typeset from the free parts of StrixOS: the ring of the design system
// and the word in the bold face.
//   ApMark { height: ApStyle.px(64); color: ApStyle.slate }
import QtQuick
import QtQuick.Shapes
import Aperture

Item {
    id: mark

    property color color: ApStyle.slate
    /// The mark of the game could be read
    readonly property bool own: picture.ready

    implicitHeight: ApStyle.px(64)
    implicitWidth: own ? height * 4 : typeset.implicitWidth

    Canvas {
        id: picture
        property bool ready: false
        readonly property string source: ApStyle.markFile
        // Drawn once at the size of the file (four times as wide as high) and shown smaller
        // through a mipmapped layer, so the fine line of LABORATORIES stays whole at the foot
        // of a card as well
        width: 512
        height: 128
        scale: mark.height / height
        transformOrigin: Item.TopLeft
        layer.enabled: ready
        layer.mipmap: true
        layer.smooth: true
        visible: ready
        renderTarget: Canvas.Image
        // A file another mark has loaded already is not announced again: look at once
        function take() { if (source !== "") { loadImage(source); check() } }
        function check() { ready = source !== "" && isImageLoaded(source) && !isImageError(source); if (ready) requestPaint() }
        Component.onCompleted: take()
        onSourceChanged: { ready = false; inked = null; take() }
        onImageLoaded: check()
        readonly property color tint: mark.color
        onTintChanged: { inked = null; requestPaint() }
        /// The mark turned into ink of its colour, at the size of the file; drawn to fit
        property var inked: null
        function ink() {
            const ctx = getContext("2d")
            const img = ctx.createImageData(source)
            const d = img.data
            // The game's mark is light on a grey plate: what is lighter than the plate is the
            // mark. Where a file brings its own transparency, that is used, less the faint
            // veil some files keep over the plate.
            let opaque = true
            for (let i = 3; i < d.length; i += 4 * 97) if (d[i] < 250) { opaque = false; break }
            const r = Math.round(tint.r * 255), g = Math.round(tint.g * 255), b = Math.round(tint.b * 255)
            for (let i = 0; i < d.length; i += 4) {
                const lum = (d[i] + d[i + 1] + d[i + 2]) / 3
                const a = opaque ? Math.max(0, Math.min(1, (lum - 132) / (250 - 132))) : Math.max(0, (d[i + 3] - 28) / (255 - 28)) * lum / 255
                d[i] = r; d[i + 1] = g; d[i + 2] = b
                d[i + 3] = Math.round(a * 255 * tint.a)
            }
            inked = img
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            if (!ready || width < 1 || height < 1) return
            if (!inked) ink()
            ctx.drawImage(inked, 0, 0, width, height)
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
