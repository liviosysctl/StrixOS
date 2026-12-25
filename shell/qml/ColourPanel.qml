// The panel of the colour picker in the dock: the colours picked last. The one under the pointer,
// or the one with the keys, stands large at the left with the four ways to write it, each a click
// away from the clipboard. A click on a colour copies it as the picker does (the marked way),
// Delete or a right click forgets it.
import QtQuick
import Strix

Surface {
    id: root

    readonly property var all: Captures.colours
    property int at: 0
    readonly property var colour: all[Math.min(at, all.length - 1)] || null
    readonly property Item first: all.length > 0 ? grid : pick

    Component.onCompleted: Captures.loadColours()

    elevation: "panel"
    stage: true
    implicitWidth: 2 * Theme.space4 + 420
    implicitHeight: body.y + body.height + Theme.space4

    Label { x: Theme.space4; y: Theme.space4; height: Theme.control; verticalAlignment: Text.AlignVCenter; text: "Colours"; textStyle: "label" }
    Button {
        id: pick
        anchors { right: parent.right; rightMargin: Theme.space4 }
        y: Theme.space4
        iconName: "pipette"
        text: "Pick a colour"
        onClicked: Captures.soon("colour")
    }

    Item {
        id: body
        x: Theme.space4
        y: Theme.space4 + Theme.control + Theme.space3
        width: parent.width - 2 * Theme.space4
        height: root.colour ? Math.max(ways.height, grid.height) : none.height

        Label {
            id: none
            visible: !root.colour
            width: parent.width
            text: "The colours you pick from the screen stay here."
            color: Theme.textMuted
            wrapMode: Text.WordWrap
        }

        Column {
            id: ways
            visible: root.colour !== null
            width: 188
            Rectangle {
                width: parent.width
                height: Theme.space7
                radius: Theme.radiusMd
                color: root.colour ? root.colour.hex : "transparent"
                border { width: Theme.lineHair; color: Theme.border }
            }
            Item { width: 1; height: Theme.space2 }
            Repeater {
                model: Captures.formats
                ListRow {
                    required property string modelData
                    width: ways.width
                    selected: Captures.format === modelData
                    text: root.colour ? root.colour[modelData] : ""
                    onClicked: {
                        Captures.keep("format", modelData)
                        Captures.copyColour(text)
                    }
                }
            }
        }

        // Six in a row, four rows
        Grid {
            id: grid
            visible: root.colour !== null
            readonly property int side: 32
            anchors.right: parent.right
            columns: 6
            spacing: Theme.space1
            activeFocusOnTab: true
            Keys.onPressed: event => {
                const step = { [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -columns, [Qt.Key_Down]: columns }[event.key]
                if (step !== undefined) root.at = Math.max(0, Math.min(root.all.length - 1, root.at + step))
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) Captures.copyColour(root.colour[Captures.format])
                else if (event.key === Qt.Key_Delete) Captures.forgetColour(root.colour)
                else return
                event.accepted = true
            }
            Repeater {
                model: root.all
                Rectangle {
                    id: swatch
                    required property var modelData
                    required property int index
                    readonly property bool marked: root.at === index
                    width: grid.side
                    height: grid.side
                    radius: Theme.radiusMd
                    color: modelData.hex
                    border { width: Theme.lineHair; color: Theme.border }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Copy " + modelData.hex
                    Accessible.onPressAction: Captures.copyColour(modelData[Captures.format])
                    Rectangle {
                        visible: swatch.marked
                        anchors { fill: parent; margins: -2 }
                        radius: parent.radius + 2
                        color: "transparent"
                        border { width: Theme.lineBold; color: grid.activeFocus ? Theme.focus : Theme.text }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) root.at = swatch.index }
                    TapHandler { onTapped: Captures.copyColour(swatch.modelData[Captures.format]) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Captures.forgetColour(swatch.modelData) }
                }
            }
        }
    }
}
