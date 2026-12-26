// Where a part lies on a scale all lines of a list share: the coldest and the warmest hour of a day
// within those of the week.
import QtQuick
import Strix

Item {
    id: root

    /// Shares of the scale from 0 to 1
    property real from: 0
    property real to: 1

    implicitWidth: 64
    implicitHeight: 4

    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.2) }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round(root.from * parent.width)
        width: Math.max(4, Math.round((root.to - root.from) * parent.width))
        height: 3
        radius: 1.5
        // From the coldest to the warmest
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.light }
            GradientStop { position: 1; color: Theme.accentText }
        }
    }
}
