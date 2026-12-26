// A picture of the desktop with rounded corners that can be pressed: on the first page of Settings
// and on Themes. `chosen` draws a ring around it, `caption` stands under it.
import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T
import Strix

T.AbstractButton {
    id: root

    property url source
    /// What a press does, for the pointer and for a screen reader
    property string name
    property bool chosen: false
    property bool pressable: true
    property real radius: Theme.radiusMd
    /// The height it is decoded at
    property int detail: 300
    /// How much closer it goes to the middle: a small one of a dark print shows only darkness
    property real closer: 1

    enabled: root.pressable
    hoverEnabled: true
    focusPolicy: root.pressable ? Qt.StrongFocus : Qt.NoFocus
    Accessible.name: root.name
    Keys.onReturnPressed: root.clicked()
    HoverHandler { enabled: root.pressable; cursorShape: Qt.PointingHandCursor }

    background: Item {
        Item {
            id: art
            anchors.fill: parent
            visible: false
            layer.enabled: true
            layer.smooth: true
            Image {
                id: picture
                anchors.fill: parent
                source: root.source
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(0, Math.round(root.detail * root.closer))
                scale: root.closer
                retainWhileLoading: true
            }
        }
        // While it is read, its place stands already
        Rectangle { anchors.fill: parent; radius: root.radius; color: Theme.surfaceSunken; visible: picture.status !== Image.Ready }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            opacity: picture.status !== Image.Ready ? 0 : root.chosen || root.hovered || !root.pressable ? 1 : 0.9
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
            ShapePath {
                fillItem: art
                strokeColor: Theme.glassEdge
                strokeWidth: Theme.lineHair
                PathRectangle { width: root.width; height: root.height; radius: root.radius }
            }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Theme.space1
            radius: root.radius + Theme.space1
            color: "transparent"
            border.width: Theme.lineBold
            border.color: Theme.accentText
            visible: root.chosen && !root.visualFocus
        }
        FocusRing { target: root; targetRadius: root.radius }
    }
}
