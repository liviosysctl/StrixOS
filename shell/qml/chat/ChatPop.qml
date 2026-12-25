// A menu over the talk. What lies under it is text, so it does not shine through.
import QtQuick
import Strix

Menu {
    background: Rectangle {
        implicitWidth: 190
        radius: Theme.radiusMd + Theme.space1
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }
    }
}
