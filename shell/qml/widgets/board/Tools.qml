// While the desktop is arranged: the options and the cross of a widget, on a plate of their own so
// nothing of the widget shows through between them.
import QtQuick
import Strix
import qs

Surface {
    id: tools

    required property var slot
    property bool shown: false

    anchors { right: parent.right; top: parent.top; margins: Theme.space2 }
    inset: Theme.space1
    elevation: "pop"
    tint: Theme.surfaceRaised
    width: buttons.width + 2 * inset
    height: buttons.height + 2 * inset
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    Rectangle { anchors.fill: parent; radius: tools.radius; color: Theme.alpha(Theme.surface, 0.8) }
    Row {
        id: buttons
        x: tools.inset
        y: tools.inset
        IconButton { id: options; visible: tools.slot.sets; iconName: "settings"; Accessible.name: "Options"; onClicked: tools.slot.board.openSheet(tools.slot.wid); Hint { of: options; text: "Options" } }
        IconButton { id: off; iconName: "x"; Accessible.name: "Take off the desktop"; onClicked: tools.slot.leave(); Hint { of: off; text: "Take off the desktop" } }
    }
}
