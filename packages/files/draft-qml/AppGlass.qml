// The ground of the app: the picture of the desktop in the light of the hour, behind smoked glass. The sun or the moon
// stands at the head of the window, beside the title. What lies on the glass sees the picture through it (AppCard).
// It is painted when the light or the window changes, once in a minute, and otherwise only shown.
import QtQuick
import QtQuick.Effects
import Strix

Item {
    id: root

    /// How wide the list at the left is
    property real side: 0
    /// 1: the picture fills the window (the chat), 0: it is only at the head
    property real open: 0
    /// The picture as the glass blurs it: a texture of the size of the window
    readonly property Item soft: soft

    /// Where the light stands in the picture. One that stands far to the left is turned to the right, so that no title
    /// lies on it
    readonly property real light: Math.max(0.47, Theme.lightAt.x)

    readonly property url picture: Theme.wallpaper()
    /// Which of the two plates shows it
    property int at: 0
    property bool begun: false
    onPictureChanged: if (begun) at = 1 - at; else begun = true

    // Both lie under the glass, which covers them: what is not visible would not be painted in full
    Item {
        id: view
        anchors.fill: parent
        clip: true
        layer.enabled: true
        // One picture passes into the next: the new one is read first, and until then the old one stays as it is
        Repeater {
            model: 2
            GitSkyPlate {
                id: plate
                required property int index
                /// It is the picture that is wanted: it follows the light
                readonly property bool wanted: root.at === index
                readonly property bool there: wanted && status === Image.Ready
                width: Math.max(root.width * 1.5, root.height * 1.8)
                height: width * 9 / 16
                Binding on x { when: plate.wanted; restoreMode: Binding.RestoreNone; value: -Math.max(0, Math.min(plate.width - root.width, root.light * plate.width - 0.64 * root.width)) }
                Binding on y { when: plate.wanted; restoreMode: Binding.RestoreNone; value: -Math.max(0, Math.min(plate.height - root.height, Theme.lightAt.y * plate.height - 0.12 * root.height)) }
                Binding on source { when: plate.wanted; restoreMode: Binding.RestoreNone; value: root.picture }
                Binding on turned { when: plate.wanted; restoreMode: Binding.RestoreNone; value: root.light - Theme.lightAt.x }
                discs: 0.69
                z: wanted ? 1 : 0
                opacity: there ? 1 : 0
                // The old one goes only when the new one covers it
                Behavior on opacity { NumberAnimation { duration: Theme.durReveal; easing.type: plate.wanted ? Easing.InOutQuad : Easing.InExpo } }
            }
        }
    }
    MultiEffect {
        id: soft
        anchors.fill: parent
        source: view
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: 40
        saturation: 0.15
        layer.enabled: true
    }
    ShaderEffect {
        anchors.fill: parent
        property Item sharp: view
        property Item soft: soft
        property size size: Qt.size(width, height)
        property real side: root.side
        property color ground: Theme.background
        property real open: root.open
        fragmentShader: Qt.resolvedUrl("AppGlass.frag.qsb")
    }
}
