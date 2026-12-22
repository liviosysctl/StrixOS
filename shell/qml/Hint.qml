// The name of a button that shows only a symbol, once the pointer rests on it or Tab reaches it,
// with the key that does the same. It has a window of its own: the bar, the dock and the quick
// panels are too low for a ToolTip of StrixUI, which has to stay inside its window. It takes no
// click and no key, so nothing that is open notices it.
//   IconButton { id: bin; iconName: "trash-2"; Hint { of: bin; text: "Delete" } }
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    /// The button; anything with `hovered`
    required property Item of
    property string text
    /// The key that does the same, as the cheat sheet writes it
    property string keys
    /// Under it, fainter: what else it does ("Right click: warmth and hours")
    property string more
    /// The side of the button it stands on: Edges.Bottom, Top, Left or Right
    property int side: Edges.Bottom

    /// A button that is pressed, or whose panel is open, needs no name any more
    readonly property bool wanted: root.text !== "" && root.of.visible && (root.of.hovered || root.of.visualFocus === true)
        && !root.of.down && root.of.open !== true
    property bool shown: false
    onWantedChanged: {
        if (root.wanted) rest.restart()
        else { rest.stop(); root.shown = false }
    }
    Timer { id: rest; interval: 500; onTriggered: root.shown = true }

    visible: false

    LazyLoader {
        active: root.shown

        PopupWindow {
            id: win
            anchor.item: root.of
            anchor.edges: root.side
            anchor.gravity: root.side
            anchor.adjustment: PopupAdjustment.Slide | PopupAdjustment.Flip
            visible: true
            color: "transparent"
            mask: Region {}
            implicitWidth: plate.width + 2 * Theme.space2
            implicitHeight: plate.height + 2 * Theme.space2

            Rectangle {
                id: plate
                anchors.centerIn: parent
                width: column.implicitWidth + 2 * Theme.space2
                height: Math.max(Theme.space5, column.implicitHeight + Theme.space1 + (root.more !== "" ? Theme.space1 : 0))
                radius: Theme.radiusMd
                color: Theme.surfaceRaised
                border { width: Theme.lineHair; color: Theme.borderStrong }

                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity { NumberAnimation { duration: Theme.durFast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

                Column {
                    id: column
                    anchors.centerIn: parent
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.space2
                        Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "caption"; color: Theme.text; text: root.text }
                        Label { visible: text !== ""; anchors.verticalCenter: parent.verticalCenter; textStyle: "caption"; color: Theme.textFaint; text: root.keys }
                    }
                    Label { visible: text !== ""; anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: Text.AlignHCenter; textStyle: "caption"; color: Theme.textFaint; text: root.more }
                }
            }
        }
    }
}
