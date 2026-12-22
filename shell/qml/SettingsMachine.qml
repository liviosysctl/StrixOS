// This machine at the top of the list of Settings: its plate, small, its name and the version. A
// press opens the first page.
import QtQuick
import QtQuick.Templates as T
import Strix

T.AbstractButton {
    id: root

    property bool named: true
    property bool chosen: false
    property string host
    property string version

    implicitHeight: Theme.control + 2 * Theme.space2
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.name: "This machine"
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    contentItem: Item {
        PlateThumb {
            id: plate
            x: root.named ? Theme.space2 : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            width: root.named ? 44 : Theme.control - Theme.space1
            height: Theme.control
            source: Theme.wallpaper()
            enabled: false
            chosen: false
        }
        Column {
            visible: root.named
            x: plate.x + plate.width + Theme.space3
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - Theme.space2
            Label { width: parent.width; textStyle: "label"; text: root.host || "This machine"; elide: Text.ElideRight }
            Label { width: parent.width; textStyle: "caption"; color: Theme.textMuted; text: root.version; elide: Text.ElideRight }
        }
    }
    background: Rectangle {
        radius: Theme.radiusMd
        color: root.chosen || root.hovered ? Theme.surfaceRaised : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
        Rectangle {
            visible: root.chosen
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.lineBold
            height: Theme.icon
            radius: width / 2
            color: Theme.accent
        }
        FocusRing { target: root }
    }
}
