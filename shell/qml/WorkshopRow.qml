// A row of two lines in a list: what it is, and under it where and when.
import QtQuick
import QtQuick.Templates as T
import Strix

T.ItemDelegate {
    id: root
    property string iconName
    property string title
    property string note
    property string word
    property bool chosen: false
    readonly property real ahead: iconName === "" ? Theme.space3 : Theme.space3 + Theme.icon + Theme.space3
    implicitHeight: 62
    hoverEnabled: true
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    Accessible.name: title + ", " + note + (word === "" ? "" : ", " + word)
    background: Rectangle { radius: Theme.radiusMd; color: root.hovered && !root.chosen ? Theme.rowOver : "transparent"; FocusRing { visible: root.visualFocus; radius: Theme.radiusMd } }
    contentItem: Item {
        Icon { visible: root.iconName !== ""; x: Theme.space3; anchors.verticalCenter: parent.verticalCenter; name: root.iconName; color: root.chosen ? Theme.accentText : Theme.textMuted }
        Label { x: root.ahead; anchors { bottom: parent.verticalCenter; bottomMargin: -2 } width: parent.width - x - Theme.space3 - (said.implicitWidth > 0 ? said.implicitWidth + Theme.space3 : 0); text: root.title; textStyle: "label"; elide: Text.ElideRight }
        Label { x: root.ahead; anchors { top: parent.verticalCenter; topMargin: 2 } width: parent.width - x - Theme.space3; text: root.note; textStyle: "caption"; color: Theme.textMuted; elide: Text.ElideRight }
        Label { id: said; anchors { right: parent.right; rightMargin: Theme.space3; bottom: parent.verticalCenter; bottomMargin: 0 } text: root.word; textStyle: "caption"; color: Theme.accentText }
    }
}
