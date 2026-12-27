// The ground of a panel that hangs from the bar (QuickPanel, the month, the tray): it grows out of the lower
// edge of the bar in a hollow curve at both sides and goes on with its light (EdgeForm). It lies under what
// stands on the plate, over the plate's own ground:
//   Surface { id: plate; elevation: "none"; Hang { from: window; radius: plate.radius } }
// One that hangs under the first or the last button is so close to the side of the screen that it goes on to
// it (`joins`): there it is one with the frame, and runs out into it at its foot in the round of the frame.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Strix

EdgeForm {
    id: root

    /// Its window, whose upper edge lies `foot` over the lower one of the bar, and which has room for the
    /// round (radiusLg) below the panel where it joins the frame
    required property var from
    /// The panel slides in under the bar: the ground stays where the bar is
    property real slide: 0
    /// The side of the screen it goes on to: Edges.Left, Edges.Right or 0. It is `aside` away
    property int joins: 0
    property real aside: Theme.space4

    /// How far it goes on: its own end lies outside of the screen
    readonly property real on: root.aside + root.radius + root.hollow

    z: -1
    anchors { fill: parent; leftMargin: root.joins === Edges.Left ? -root.on : 0; rightMargin: root.joins === Edges.Right ? -root.on : 0 }
    side: Edges.Top
    radius: Theme.radiusLg
    foot: Theme.lineBold
    place: Qt.point(root.from.anchor.rect.x, root.from.anchor.rect.y)
    transform: Translate { y: root.slide }

    Loader {
        id: joint
        active: root.joins !== 0
        // The round and the frame beside it, up to the side of the screen; its first line lies on the edge of the panel
        readonly property bool atLeft: root.joins === Edges.Left
        readonly property real frame: Play.framed ? root.frame : 0
        x: atLeft ? root.on - root.aside : root.width - root.on + root.aside - width
        y: root.height - 1
        width: Theme.radiusLg + frame
        height: Theme.radiusLg + 1
        sourceComponent: Item {
            id: round
            clip: true
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.surface
                    strokeColor: "transparent"
                    fillRule: ShapePath.OddEvenFill
                    PathRectangle { width: round.width; height: round.height }
                    PathRectangle { x: opening.x; y: opening.y; width: opening.width; height: opening.height; radius: Theme.radiusLg }
                }
            }
            // The picture beside it, of which one corner is seen
            Item {
                id: opening
                x: joint.atLeft ? joint.frame : round.width - joint.frame - width
                width: 8 * Theme.radiusLg
                height: width
                Lit {
                    turn: -1; radius: Theme.radiusLg; lies: 0; dust: 0; edge: 1.1; answers: false
                    aimed: false
                    from: Qt.point(root.light.x - joint.x - opening.x, root.light.y - joint.y)
                }
            }
        }
    }
}
