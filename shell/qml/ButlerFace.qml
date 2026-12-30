// The face of the assistant wherever he lives: with everything he does where the module for it is there
// (packages/butler), else as the head of the design system. What he does comes from Butler.
//   ButlerFace { anchors.fill: parent; moves: widget.live }
import QtQuick
import Strix

Item {
    id: root

    property bool moves: true
    property bool arrives: false
    /// A press shows once more what he has
    property bool presses: true

    Accessible.role: Accessible.Graphic
    Accessible.name: Butler.name + ": " + Butler.words

    Loader {
        id: living
        anchors.fill: parent
        // Whether he arrives counts at the moment he is made
        Component.onCompleted: living.setSource("LivingButler.qml", { arrives: root.arrives, moves: root.moves })
        onLoaded: item.moves = Qt.binding(() => root.moves)
    }
    Loader {
        anchors.centerIn: parent
        active: living.status === Loader.Error
        sourceComponent: StrixButler {
            width: Math.min(root.width, root.height) * 0.72
            ink: Theme.text
            mood: ButlerMoods.plain(Butler.mood)
            breathes: root.moves
            running: root.moves
        }
    }
    TapHandler {
        enabled: root.presses && living.item !== null
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: point => living.item.tap(point.position.x, point.position.y)
    }
}
