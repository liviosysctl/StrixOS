// Cuts the corners off a picture that stands in a card, concentric with the card's own.
import QtQuick
import QtQuick.Effects
import Strix

MultiEffect {
    id: root
    property real radius: Theme.radiusLg - 5
    maskEnabled: true
    maskThresholdMin: 0.5
    maskSpreadAtMin: 1
    maskSource: Item { parent: root; width: root.width; height: root.height; visible: false; layer.enabled: true; Rectangle { anchors.fill: parent; radius: root.radius } }
}
