// Two to four short options side by side (Segmented) for a value that also changes from elsewhere:
// after a press it follows `currentIndex` again, once what it stands for had time to change.
import QtQuick
import Strix

Item {
    id: root

    property var model: []
    property int currentIndex: 0
    signal activated(int index)

    implicitWidth: segments.implicitWidth
    implicitHeight: segments.implicitHeight

    Segmented {
        id: segments
        model: root.model
        currentIndex: root.currentIndex
        onActivated: index => { root.activated(index); settle.restart() }
    }
    Timer {
        id: settle
        interval: 2000
        onTriggered: segments.currentIndex = Qt.binding(() => root.currentIndex)
    }
}
