// The pictures of an album on Settings › Themes, four in a row with their names and colours: a
// press puts one on the desktop. The one that is there has a ring.
import QtQuick
import Strix

Item {
    id: root

    property string album
    property bool busy: false
    signal chosen(string plate)

    readonly property var plates: Theme.albums[root.album] ? Theme.albums[root.album].plates : []
    readonly property int columns: width > 520 ? 4 : 3
    readonly property real cell: (width - (columns - 1) * Theme.space4) / columns

    implicitHeight: grid.height + 2 * Theme.space4

    Grid {
        id: grid
        y: Theme.space4
        columns: root.columns
        columnSpacing: Theme.space4
        rowSpacing: Theme.space4
        Repeater {
            model: root.plates
            Column {
                id: one
                required property var modelData
                readonly property bool now: Theme.album === root.album && Theme.plate === modelData.id
                width: root.cell
                spacing: Theme.space1
                SettingsPlate {
                    width: parent.width
                    height: Math.round(width * 9 / 16)
                    detail: 180
                    source: Theme.plateFile(root.album, one.modelData.id)
                    name: one.modelData.title + ", " + one.modelData.short
                    chosen: one.now
                    // Not disabled while one is put on: the keyboard would lose its place
                    onClicked: if (!one.now && !root.busy) root.chosen(one.modelData.id)
                }
                Item {
                    width: parent.width
                    height: title.height
                    Label {
                        id: title
                        width: parent.width - colours.width - Theme.space2
                        topPadding: Theme.space1
                        textStyle: "caption"
                        color: one.now ? Theme.text : Theme.textMuted
                        text: one.modelData.title
                        elide: Text.ElideRight
                    }
                    PlateColours {
                        id: colours
                        plate: one.modelData
                        anchors { right: parent.right; verticalCenter: title.verticalCenter; verticalCenterOffset: Theme.space1 / 2 }
                    }
                }
            }
        }
    }
}
