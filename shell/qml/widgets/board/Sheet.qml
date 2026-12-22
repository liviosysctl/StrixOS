// The options of one widget, on a plate beside it. Every change shows on the widget at once and is
// kept; there is nothing to confirm. Escape or a press elsewhere closes it.
import QtQuick
import Strix
import qs.widgets

FocusScope {
    id: root

    required property var board
    required property string wid

    readonly property Item slot: { board.places.told; return board.item(wid) }
    readonly property var kind: slot ? Kinds.of(slot.type) : null
    readonly property real gap: Theme.space2
    /// Beside the widget where there is room, at the right first, else over its middle
    readonly property bool after: slot && slot.x + slot.width + gap + width <= board.width
    readonly property bool before: slot && slot.x - gap - width >= 0

    width: 320
    height: list.height + 2 * Theme.space4
    x: !slot ? 0 : after ? slot.x + slot.width + gap : before ? slot.x - gap - width : Math.max(0, Math.min(board.width - width, slot.x + (slot.width - width) / 2))
    y: !slot ? 0 : Math.max(0, Math.min(board.height - height, slot.y))

    property bool here: false
    Component.onCompleted: { here = true; Qt.callLater(root.take) }
    onWidChanged: Qt.callLater(root.take)
    /// The keys go to the first thing one can type into
    function take() {
        for (let i = 0; i < lines.count; i++) if (lines.itemAt(i) && lines.itemAt(i).take()) return
        root.forceActiveFocus()
    }
    opacity: here && kind ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }

    Floating {
        anchors.fill: parent
        board: root.board
        at: Qt.point(root.x, root.y)
        veil: 0.55
        Column {
            id: list
            x: Theme.space4
            y: Theme.space4
            width: root.width - 2 * Theme.space4
            spacing: Theme.space4
            Item {
                width: parent.width
                height: Theme.control
                Label { anchors.verticalCenter: parent.verticalCenter; text: root.kind ? root.kind.name : ""; textStyle: "subtitle" }
                Button { anchors.right: parent.right; variant: "quiet"; text: "Close"; onClicked: root.board.sheetFor = "" }
            }
            Repeater {
                id: lines
                model: root.kind && root.kind.options ? root.kind.options : []
                Option {
                    required property var modelData
                    width: list.width
                    option: modelData
                    item: root.slot ? root.slot.item : null
                    onKept: value => root.board.places.setOption(root.wid, modelData.key, value)
                }
            }
        }
    }
}
