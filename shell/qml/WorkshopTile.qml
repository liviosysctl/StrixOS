// One tile of the dashboard. A press on it lets it grow from its place until it fills the window, Escape or the button
// in its corner brings it back. What is in it stays the same thing and gets more room: `grown` goes from 0 to 1.
//   WorkshopTile { id: tile; name: "usage"; place: …; full: …; glass: ground; WorkshopUsage { anchors.fill: parent; tile: tile } }
import QtQuick
import Strix

FocusScope {
    id: root

    property string name
    /// What it is called for somebody who hears it
    property string title
    property rect place
    property rect full
    property Item glass
    default property alias content: inside.data

    readonly property bool open: WorkshopStore.page === name
    /// Another one is open
    readonly property bool away: WorkshopStore.page !== "" && !open
    property real grown: open ? 1 : 0
    Behavior on grown { NumberAnimation { duration: Theme.durFlip; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut } }
    function mix(a, b) { return a + (b - a) * grown }

    x: mix(place.x, full.x)
    y: mix(place.y, full.y)
    width: mix(place.width, full.width)
    height: mix(place.height, full.height)
    z: open ? 2 : grown > 0 ? 1 : 0
    enabled: !away
    opacity: away ? 0 : 1
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.durBase } }

    activeFocusOnTab: !open
    Accessible.role: Accessible.Button
    Accessible.name: title
    Keys.onReturnPressed: event => { if (open) event.accepted = false; else WorkshopStore.page = name }

    FilesCard { anchors.fill: parent; glass: root.glass; moved: root.x + root.y + root.width }
    // Under everything that is pressed by itself
    MouseArea {
        id: press
        anchors.fill: parent
        enabled: !root.open
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: WorkshopStore.page = root.name
    }
    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusLg
        color: "transparent"
        border.width: Theme.lineHair
        border.color: Theme.alpha(Theme.light, 0.55)
        opacity: !root.open && (press.containsMouse || root.activeFocus) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    }
    Item { id: inside; anchors.fill: parent }

    IconButton {
        id: corner
        anchors { top: parent.top; right: parent.right; margins: Theme.space3 }
        iconName: root.open ? "x" : "arrow-up-right"
        opacity: root.open || press.containsMouse || hovered ? 1 : 0.4
        Accessible.name: root.open ? "Make it small again" : "Enlarge"
        onClicked: if (root.open) WorkshopStore.back(); else WorkshopStore.page = root.name
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    }
}
