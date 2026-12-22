// One setting the search of Settings found: its name and the page it is on.
import QtQuick
import QtQuick.Templates as T
import Strix

T.AbstractButton {
    id: root

    /// { title, page, row, icon, where }
    property var hit: ({})
    property bool chosen: false

    implicitHeight: Theme.control + Theme.space4
    hoverEnabled: true
    focusPolicy: Qt.NoFocus
    Accessible.name: root.hit.title + ", " + root.hit.where
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    contentItem: Item {
        Icon {
            id: mark
            x: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            name: root.hit.icon || ""
            color: root.chosen ? Theme.text : Theme.textMuted
        }
        Column {
            x: mark.x + Theme.icon + Theme.space3
            width: parent.width - x - Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            Label { width: parent.width; text: root.hit.title || ""; elide: Text.ElideRight }
            Label { width: parent.width; textStyle: "caption"; color: Theme.textMuted; text: root.hit.where || ""; elide: Text.ElideRight }
        }
    }
    background: Rectangle {
        radius: Theme.radiusMd
        color: root.chosen || root.hovered ? Theme.surfaceRaised : "transparent"
        Rectangle {
            visible: root.chosen
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.lineBold
            height: Theme.icon
            radius: width / 2
            color: Theme.accent
        }
    }
}
