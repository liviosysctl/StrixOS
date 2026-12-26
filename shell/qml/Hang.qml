// The ground of a panel that hangs from the bar (QuickPanel, the month, the tray): the form of the bar
// once more (EdgeForm), which grows out of its lower edge and goes on with its light. It lies under
// what stands on the plate, over the plate's own ground:
//   Surface { id: plate; elevation: "none"; Hang { at: window.place; from: window; radius: plate.radius } }
// `at` is what the bar says about the place (Bar.hang): flush with one end of the bar, whose side then
// goes on in that of the panel, or free, with a hollow curve at both sides.
import QtQuick
import Quickshell
import Strix

EdgeForm {
    id: root

    /// { x, start, end }: where it hangs
    required property var at
    /// Its window, whose upper edge lies `foot` over the lower one of the bar
    required property var from
    /// The panel slides in under the bar: the ground stays where the bar is
    property real slide: 0

    z: -1
    anchors.fill: parent
    side: Edges.Top
    radius: Theme.radiusLg
    foot: Theme.lineBold
    flushStart: root.at.start
    flushEnd: root.at.end
    place: Qt.point(root.from.anchor.rect.x, root.from.anchor.rect.y)
    transform: Translate { y: root.slide }
}
