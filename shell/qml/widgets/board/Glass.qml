// What stands under a plate on the board: the picture behind it, blurred (Frost), and a little
// darker, so words are read on the brightest plate as on the darkest. `x` and `y` of what it
// belongs to are given as `at`, as a binding does not follow the move of a parent.
import QtQuick
import Strix

Item {
    id: root

    required property var board
    property real radius: Theme.radiusLg
    /// Where it stands on the board
    property point at
    property real veil: board.veil

    Frost {
        anchors.fill: parent
        visible: root.board.backdrop.toString() !== "" && root.board.backdropArea !== null
        source: root.board.backdrop
        area: root.board.backdropArea
        at: {
            root.board.x; root.board.y; root.board.width
            return root.board.backdropArea ? root.board.mapToItem(root.board.backdropArea, root.at.x, root.at.y) : Qt.point(0, 0)
        }
        radius: root.radius
    }
    Rectangle { anchors.fill: parent; radius: root.radius; color: Theme.alpha(Theme.background, root.veil) }
}
