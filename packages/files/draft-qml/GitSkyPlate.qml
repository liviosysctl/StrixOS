// A copy of the shell's own (StrixOS shell/qml), for this window by itself.
// A plate in the light of the hour. Where one sees the sky on it (GitSky.view), the sun and the moon stand
// there as they stand outside, and their light falls on the drawing: ink.jpg is the drawing without
// its paper, mask.png what stands before the sky, GitSky.frag the light. Any other plate is drawn as it is.
// It is painted once for every change, once in a minute, and otherwise only shown.
import QtQuick
import Strix

Item {
    id: root

    /// The picture as Theme names it, and the size it is decoded at, as with Image
    property url source
    property var sourceSize: undefined
    /// The size of the discs, 1 for that of the desktop
    property real discs: 1
    /// How far the sky is turned to the right, as a share of the width
    property real turned: 0

    readonly property var view: GitSky.view(root.source)
    readonly property int status: !root.view ? plain.status : ink.status === Image.Ready ? before.status : ink.status
    readonly property string parts: root.view ? GitSky.folder + root.view.name + "/" : ""

    Image {
        id: plain
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        sourceSize: root.sourceSize
        asynchronous: true
        source: root.view ? "" : root.source
    }

    // Cropped like the plain plate: else a screen that is not 16 to 9 gets it decoded too small
    Image { id: ink; visible: false; asynchronous: true; fillMode: Image.PreserveAspectCrop; sourceSize: root.sourceSize; source: root.parts ? root.parts + "ink.jpg" : "" }
    Image { id: before; visible: false; asynchronous: true; source: root.parts ? root.parts + "mask.png" : "" }
    Item {
        anchors.fill: parent
        clip: true
        visible: !!root.view && root.status === Image.Ready
        ShaderEffect {
            // Cropped as an Image would be: all plates are 16 to 9
            anchors.centerIn: parent
            width: Math.max(parent.width, parent.height * 16 / 9)
            height: width * 9 / 16
            layer.enabled: true
            readonly property var now: GitSky.seen(root.view)
            readonly property real size: root.discs * ((root.view || {}).disc || 1)
            property Image ink: ink
            property Image mask: before
            property vector4d sun: Qt.vector4d(now.sun.x + root.turned, now.sun.y, now.sun.alt, 0.075 * size)
            property vector4d moon: Qt.vector4d(now.moon.x + root.turned, now.moon.y, now.moon.alt, 0.082 * size)
            property vector2d face: Qt.vector2d(now.moon.lit, now.moon.edge)
            /// Where the sky ends, where still water begins that mirrors it, whether the disc shows
            /// through the bright gaps of what stands before it, and over how much of the height the
            /// shore passes into the water
            property vector4d land: Qt.vector4d((root.view || {}).horizon || 0.635, (root.view || {}).shore || 2, (root.view || {}).gaps || 0, (root.view || {}).mist || 0.02)
            fragmentShader: Qt.resolvedUrl("GitSky.frag.qsb")
        }
    }
}
