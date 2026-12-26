// The ground of a panel that hangs from the bar (QuickPanel, the month, the tray): the form of the bar
// once more (EdgeForm), which grows out of its lower edge in a hollow curve at both sides and goes on
// with its light. It lies under what stands on the plate, over the plate's own ground:
//   Surface { id: plate; elevation: "none"; Hang { from: window; radius: plate.radius } }
import QtQuick
import Quickshell
import Strix

EdgeForm {
    id: root

    /// Its window, whose upper edge lies `foot` over the lower one of the bar
    required property var from
    /// The panel slides in under the bar: the ground stays where the bar is
    property real slide: 0

    z: -1
    anchors.fill: parent
    side: Edges.Top
    radius: Theme.radiusLg
    foot: Theme.lineBold
    place: Qt.point(root.from.anchor.rect.x, root.from.anchor.rect.y)
    transform: Translate { y: root.slide }
}
