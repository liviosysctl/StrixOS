// The place that is kept free for the chat with Claude Code inside the app. It is empty until a way for it is found.
import QtQuick
import QtQuick.Shapes
import Strix

Item {
    id: root
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Theme.alpha(Theme.surfaceSunken, 0.35)
            strokeColor: Theme.alpha(Theme.text, 0.26)
            strokeWidth: 1.25
            strokeStyle: ShapePath.DashLine
            dashPattern: [5, 5]
            PathRectangle { x: 1; y: 1; width: root.width - 2; height: root.height - 2; radius: Theme.radiusLg }
        }
    }
    WorkshopHead { text: "Claude Code"; note: "Comes later" }
    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.space5, 380)
        spacing: Theme.space2
        Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "square-terminal"; size: 34; color: Theme.textFaint }
        Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Kept free for the chat"; textStyle: "aside"; color: Theme.textMuted }
        Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Until then a session opens in the terminal."; color: Theme.textFaint; wrapMode: Text.WordWrap }
    }
    // Where one will write
    Shape {
        x: Theme.space4
        y: root.height - height - Theme.space4
        width: root.width - 2 * x
        height: 52
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeColor: Theme.alpha(Theme.text, 0.16)
            strokeWidth: 1.25
            strokeStyle: ShapePath.DashLine
            dashPattern: [5, 5]
            PathRectangle { x: 1; y: 1; width: root.width - 2 * Theme.space4 - 2; height: 50; radius: Theme.radiusMd }
        }
    }
}
