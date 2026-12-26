// A plate that floats over the board (the shelf, the options).
import QtQuick
import Strix

Item {
    id: root

    property alias inset: plate.inset
    property alias elevation: plate.elevation
    property alias radius: plate.radius
    default property alias content: plate.content

    // A press beside the controls is no press on the widgets under the plate
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: {} }
    Surface { id: plate; anchors.fill: parent }
}
