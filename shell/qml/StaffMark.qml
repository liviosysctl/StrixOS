// The face of one of the staff where it has acted in Strix: the mark the design system gives a
// program (Avatar with bot: a square with small corners, so a program never looks like a
// person), with its portrait in it in place of the bot symbol (Staff). Without a portrait on
// this machine it is that mark as it is.
//   StaffMark { who: "anger"; size: 24 }
import QtQuick
import Quickshell.Widgets
import Strix

Item {
    id: root

    property string who: "glados"
    property string mood: Staff.mood(who)
    property int size: 20
    readonly property url face: Staff.portrait(who, mood)
    readonly property bool hasFace: face.toString() !== ""

    implicitWidth: size
    implicitHeight: size

    Avatar {
        visible: !root.hasFace
        anchors.fill: parent
        size: root.size
        name: Staff.name(root.who)
        bot: true
    }
    ClippingRectangle {
        visible: root.hasFace
        anchors.fill: parent
        // The corners of the bot mark, smaller on a small mark so that it stays a square
        radius: Math.min(Theme.radiusSm, Math.round(root.size * 0.22))
        color: Theme.surfaceRaised
        border.width: Theme.lineHair
        border.color: Theme.borderStrong
        contentInsideBorder: true
        Image {
            // Small, only the middle of the portrait: the eye, the face
            readonly property real zoom: root.size <= 20 ? 1.4 : 1
            anchors.centerIn: parent
            width: parent.width * zoom
            height: parent.height * zoom
            source: root.face
            sourceSize: Qt.size(Math.max(64, root.size * 2), Math.max(64, root.size * 2))
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: true
        }
    }
}
