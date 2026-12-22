// A plate that floats over the board (the shelf, the options): the glass and the plate on it.
import QtQuick
import Strix

Item {
    id: root

    required property var board
    property alias inset: plate.inset
    property alias elevation: plate.elevation
    property alias radius: plate.radius
    property alias veil: glass.veil
    /// Where it stands on the board, when that is not simply x and y
    property point at: Qt.point(x, y)
    default property alias content: plate.content

    Glass { id: glass; anchors.fill: parent; board: root.board; radius: plate.radius; at: root.at }
    // A press beside the controls is no press on the widgets under the plate
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: {} }
    Surface { id: plate; anchors.fill: parent }
}
