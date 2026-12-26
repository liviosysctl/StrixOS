// The sky of the desktop at the head of a window: the same plate in the same light, running out into
// the ground of the window. It shows the part where the sun or the moon stands, and one that stands
// far to the left is turned so far to the right that no title lies on it.
import QtQuick
import Strix

Item {
    id: root

    /// How much of the ground covers it at its top
    property real cover: 0.42
    clip: true

    /// Where the light stands in the picture
    readonly property real at: Math.max(0.455, Theme.lightAt.x)

    SkyPlate {
        // Larger than the window, so that the light can stand beside the title and not behind it
        width: root.width * 1.45
        height: width * 9 / 16
        x: -Math.max(0, Math.min(width - root.width, root.at * width - 0.66 * root.width))
        y: -Math.max(0, Math.min(0.62 * height - root.height, Theme.lightAt.y * height - 0.32 * root.height))
        source: Theme.wallpaper()
        discs: 0.69
        turned: root.at - Theme.lightAt.x
    }
    Rectangle {
        anchors.fill: parent
        // look: gradient because the picture runs out into the ground, without an edge
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(Theme.background, root.cover) }
            GradientStop { position: 0.35; color: Theme.alpha(Theme.background, root.cover + 0.14) }
            GradientStop { position: 0.7; color: Theme.alpha(Theme.background, 0.84) }
            GradientStop { position: 1; color: Theme.background }
        }
    }
}
