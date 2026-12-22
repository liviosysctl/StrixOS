// The smoked strip at the foot of a picture that runs to the edges of its plate: whatever the
// picture is, the words on the strip keep their ground. It covers the round corners below.
import QtQuick
import Strix

Item {
    id: root

    property real radius: Theme.radiusLg
    default property alias body: inner.data

    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }

    Item {
        anchors.fill: parent
        clip: true
        Rectangle {
            anchors { fill: parent; topMargin: -root.radius; margins: Theme.lineHair }
            radius: root.radius - Theme.lineHair
            color: Theme.alpha(Theme.background, 0.84)
        }
    }
    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.16) }
    Item { id: inner; anchors { fill: parent; leftMargin: Theme.space3; rightMargin: Theme.space3 } }
}
