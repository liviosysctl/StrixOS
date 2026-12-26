// The panel of the recording in the dock: which sound a recording has, the whole screen instead of
// a region, and the recordings made last. A click plays one.
import QtQuick
import Strix

Surface {
    id: root

    readonly property var all: Captures.recordings.slice(0, 5)
    readonly property Item first: whole

    Component.onCompleted: Captures.loadRecordings()

    elevation: "panel"
    stage: true
    implicitWidth: 400
    implicitHeight: column.implicitHeight + 2 * Theme.space4

    Column {
        id: column
        x: Theme.space4
        y: Theme.space4
        width: parent.width - 2 * Theme.space4
        spacing: Theme.space3

        Item {
            width: parent.width
            height: whole.height
            Label { anchors.verticalCenter: parent.verticalCenter; text: "Recording"; textStyle: "label" }
            // Between the brackets of a viewfinder
            Button { id: whole; anchors.right: parent.right; effect: "brackets"; text: "Record this screen"; onClicked: Captures.soon("record-screen") }
        }
        Item {
            width: parent.width
            height: Theme.control
            Label { anchors.verticalCenter: parent.verticalCenter; text: "Sound"; color: Theme.textMuted }
            Segmented {
                anchors.right: parent.right
                model: Captures.soundNames
                currentIndex: Math.max(0, Captures.sounds.indexOf(Captures.sound))
                onActivated: index => Captures.keep("sound", Captures.sounds[index])
            }
        }
        Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
        Contours { visible: root.all.length === 0; width: parent.width; height: 180; title: "No recordings yet"; text: "Recordings you make stay here." }
        Column {
            visible: root.all.length > 0
            width: parent.width
            Repeater {
                model: root.all
                ListRow {
                    id: row
                    required property var modelData
                    width: parent.width
                    iconName: "video"
                    text: Captures.when(modelData.at)
                    detail: hovered || visualFocus ? "" : Captures.weight(modelData.size)
                    onClicked: { Captures.show(modelData.path); Popups.close() }
                    Keys.onDeletePressed: Captures.trash(modelData.path)
                    CaptureActions { visible: row.hovered || row.visualFocus; anchors { right: parent.right; verticalCenter: parent.verticalCenter } path: row.modelData.path }
                }
            }
        }
    }
}
