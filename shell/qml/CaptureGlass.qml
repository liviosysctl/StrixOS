// The glass at the pointer while something of the screen is chosen (CaptureScreen): the pixels
// around it eight times as large, the one under it framed, and with `named` its colour.
import QtQuick
import Strix

Item {
    id: root

    /// The still, an Image as large as the screen
    required property Image still
    /// The pointer on the screen, and how many pixels of the still one of the screen is
    property point at
    property real by: 1
    property bool named: false

    /// An odd number, so one pixel is in the middle
    readonly property int across: 17
    readonly property int times: 8
    readonly property int side: across * times
    readonly property int px: Math.floor(at.x * by)
    readonly property int py: Math.floor(at.y * by)

    width: side + 2 * Theme.lineHair
    height: side + (named ? Theme.space6 : 0) + 2 * Theme.lineHair
    // Beside the pointer, on the side where there is room
    x: at.x + Theme.space5 + width > still.width ? at.x - Theme.space5 - width : at.x + Theme.space5
    y: at.y + Theme.space5 + height > still.height ? at.y - Theme.space5 - height : at.y + Theme.space5

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMd
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }
    }
    // Over the edge of the screen there is nothing: the ground of the plate shows
    ShaderEffectSource {
        x: Theme.lineHair
        y: Theme.lineHair
        width: root.side
        height: root.side
        sourceItem: root.still
        readonly property int half: (root.across - 1) / 2
        sourceRect: Qt.rect((root.px - half) / root.by, (root.py - half) / root.by, root.across / root.by, root.across / root.by)
        textureSize: Qt.size(root.across, root.across)
        smooth: false
    }
    Rectangle {
        x: Theme.lineHair + (root.across - 1) / 2 * root.times - 1
        y: x
        width: root.times + 2
        height: width
        color: "transparent"
        // look: colour because one white and one black line are seen on a picture of any colour
        border { width: Theme.lineHair; color: "white" }
        // look: colour because it is the black one of the two
        Rectangle { anchors { fill: parent; margins: -1 } color: "transparent"; border { width: Theme.lineHair; color: "black" } }
    }
    Row {
        visible: root.named
        anchors { bottom: parent.bottom; bottomMargin: (Theme.space6 - height) / 2; horizontalCenter: parent.horizontalCenter }
        spacing: Theme.space2
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.icon
            height: Theme.icon
            radius: Theme.radiusSm
            color: eye.colour
            border { width: Theme.lineHair; color: Theme.borderStrong }
        }
        Label { textStyle: "code"; color: Theme.text; text: eye.colour }
    }

    // One pixel of the still, read to say its colour
    Canvas {
        id: eye
        // look: colour because it is what was read from the picture and none of the interface
        property string colour: "#000000"
        width: 1
        height: 1
        opacity: 0
        renderStrategy: Canvas.Immediate
        onPaint: {
            if (!root.named || !root.visible) return
            const ctx = getContext("2d")
            ctx.drawImage(root.still.source, root.px, root.py, 1, 1, 0, 0, 1, 1)
            const d = ctx.getImageData(0, 0, 1, 1).data
            eye.colour = "#" + [d[0], d[1], d[2]].map(v => ("0" + v.toString(16)).slice(-2)).join("")
        }
        Component.onCompleted: loadImage(root.still.source)
        onImageLoaded: requestPaint()
        Connections {
            target: root
            function onPxChanged() { eye.requestPaint() }
            function onPyChanged() { eye.requestPaint() }
            function onNamedChanged() { eye.requestPaint() }
        }
    }
}
