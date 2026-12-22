// A line of a list to press: its row is text, detail, icon and on; the one that holds carries a tick.
import QtQuick
import Strix
import qs.widgets.parts

Entry {
    required property var modelData
    property var row: ({})
    x: Theme.space2
    width: parent.width - 2 * Theme.space2
    height: Theme.control
    presses: true
    text: row.text || ""
    detail: row.detail || ""
    iconName: row.on === true ? "check" : row.icon || ""
    indented: iconName !== "" || row.on !== undefined
    activeFocusOnTab: true
    Keys.onReturnPressed: pressed()
    Keys.onSpacePressed: pressed()
    Rectangle { anchors { fill: parent; leftMargin: -Theme.space2; rightMargin: -Theme.space2 } visible: parent.activeFocus; radius: Theme.radiusSm; color: "transparent"; border.width: 1; border.color: Theme.focus }
}
