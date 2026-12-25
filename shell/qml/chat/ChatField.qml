// The field: what Livio writes, what goes with it, and to the right of it the one button. It grows
// with the words. Remarks that wait are counted; without a margin they are listed here.
import QtQuick
import Strix
import qs

Item {
    id: root

    required property var app
    readonly property var store: app.store
    property var remarks: []
    property bool listed: false
    implicitHeight: (pause.visible ? pause.height + Theme.space3 : 0) + well.height

    ChatPause { id: pause; visible: root.store.paused !== null; width: parent.width; paused: root.store.paused || ({}) }

    Rectangle {
        id: well
        y: parent.height - height
        width: parent.width
        height: inside.implicitHeight + Theme.space3 + Theme.space2
        radius: Theme.radiusMd + Theme.space2
        color: Theme.alpha(Theme.surfaceSunken, 0.6)
        border { width: Theme.lineHair; color: words.activeFocus ? Theme.textMuted : Theme.borderStrong }

        Column {
            id: inside
            x: Theme.space2
            y: Theme.space3
            width: parent.width - 2 * x
            spacing: Theme.space2

            Column {
                visible: root.listed && root.remarks.length > 0
                width: parent.width
                spacing: Theme.space2
                Repeater {
                    model: root.listed ? root.remarks : []
                    Item {
                        required property var modelData
                        width: parent.width
                        height: both.implicitHeight
                        Column {
                            id: both
                            x: Theme.space2
                            width: parent.width - Theme.control - x
                            Label { width: parent.width; elide: Text.ElideRight; textStyle: "motto"; color: Theme.textMuted; text: "“" + modelData.quote + "”" }
                            Label { width: parent.width; wrapMode: Text.WordWrap; text: modelData.note }
                        }
                        IconButton { anchors.right: parent.right; iconName: "x"; Accessible.name: "Remove this remark" }
                    }
                }
            }
            Row {
                visible: root.store.attached.length > 0
                x: Theme.space1
                spacing: Theme.space2
                Repeater { model: root.store.attached; Row { required property string modelData; spacing: Theme.space1; Icon { anchors.verticalCenter: parent.verticalCenter; name: "file-text" } Label { anchors.verticalCenter: parent.verticalCenter; text: modelData } } }
            }
            TextEdit {
                id: words
                x: Theme.space2
                width: parent.width - 2 * x
                height: Math.max(implicitHeight, 22)
                wrapMode: TextEdit.Wrap
                color: Theme.text
                selectionColor: Theme.accentSoft
                selectedTextColor: Theme.text
                font { family: Theme.sans; pixelSize: 14 }
                text: root.store.typed
                cursorDelegate: Rectangle { width: 1; color: Theme.accent; visible: words.cursorVisible }
                Label { visible: words.length === 0; font.pixelSize: 14; color: Theme.textFaint; text: root.store.hint }
            }
            Item {
                width: parent.width
                height: Theme.control
                Row {
                    IconButton { id: add; iconName: "plus"; Accessible.name: "Add files"; ToolTip { text: "Add files, or drop them here"; visible: add.hovered } }
                    IconButton { id: shot; iconName: "app-window"; Accessible.name: "Send the open window"; ToolTip { text: "Send the window behind this one"; visible: shot.hovered } }
                    IconButton { id: speak; iconName: "mic"; Accessible.name: "Dictate"; ToolTip { text: "Dictate"; visible: speak.hovered } }
                }
                Row {
                    anchors.right: parent.right
                    spacing: Theme.space1
                    Label {
                        visible: root.remarks.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        rightPadding: Theme.space2
                        color: Theme.accentText
                        text: root.remarks.length === 1 ? "1 remark goes with it" : root.remarks.length + " remarks go with it"
                    }
                    Button { variant: "quiet"; text: root.store.model }
                    Button { variant: "primary"; leftPadding: 7; iconName: root.store.writing ? "square" : "arrow-up"; Accessible.name: root.store.writing ? "Stop" : "Send" }
                }
            }
        }
    }
}
