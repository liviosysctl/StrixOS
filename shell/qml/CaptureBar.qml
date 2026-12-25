// The bar at the foot of the screen while something of it is chosen (CaptureScreen): what it
// becomes, what belongs to that, the region of the last time, once more in three seconds.
import QtQuick
import Strix

Surface {
    id: root

    required property var capture
    /// The screen it stands on
    required property string name
    /// The pointer is on it: nothing under it is meant
    readonly property bool over: visible && hover.hovered
    /// The region of the last time, when it was on this screen
    readonly property var last: Captures.kept.last && Captures.kept.last.screen === name && capture.mode !== "colour" ? Captures.kept.last : null
    signal again()

    elevation: "panel"
    inset: Theme.space1
    width: column.implicitWidth + 2 * Theme.space2
    height: column.implicitHeight + 2 * Theme.space2

    // No glass: what is behind it is a picture that would shine through the words
    Rectangle { anchors { fill: parent; margins: Theme.lineHair } radius: root.radius - Theme.lineHair; color: Theme.surface }
    HoverHandler { id: hover }
    MouseArea { anchors.fill: parent }

    component Line: Rectangle { width: Theme.lineHair; height: Theme.icon; anchors.verticalCenter: parent ? parent.verticalCenter : undefined; color: Theme.border }

    Column {
        id: column
        x: Theme.space2
        y: Theme.space2
        spacing: Theme.space2

        Row {
            id: row
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space1
            Repeater {
                model: root.capture.modes
                Chip {
                    required property var modelData
                    plate: false
                    focusPolicy: Qt.NoFocus
                    iconName: modelData.iconName
                    text: modelData.name
                    on: root.capture.mode === modelData.id
                    onClicked: root.capture.mode = modelData.id
                }
            }
            Line {}
            Chip { visible: root.last !== null; plate: false; focusPolicy: Qt.NoFocus; iconName: "history"; text: "Last region"; onClicked: root.again() }
            Chip { plate: false; focusPolicy: Qt.NoFocus; iconName: "clock"; text: "In 3 s"; onClicked: root.capture.wait() }
        }

        // What belongs to a recording and to a colour
        Row {
            visible: root.capture.mode === "record" || root.capture.mode === "colour"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space3
            Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "caption"; color: Theme.textMuted; text: root.capture.mode === "record" ? "Sound" : "Copy as" }
            Segmented {
                id: choice
                readonly property bool record: root.capture.mode === "record"
                readonly property var ids: record ? Captures.sounds : Captures.formats
                model: record ? Captures.soundNames : ["HEX", "RGB", "HSL", "OKLCH"]
                Binding on currentIndex { value: Math.max(0, choice.ids.indexOf(choice.record ? Captures.sound : Captures.format)); restoreMode: Binding.RestoreNone }
                onActivated: index => Captures.keep(record ? "sound" : "format", ids[index])
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space3
            component Say: Label { height: Theme.mark; verticalAlignment: Text.AlignVCenter; textStyle: "caption"; color: Theme.textFaint }
            Say { text: root.capture.mode === "colour" ? "Click a colour" : "Click a window or drag a region" }
            Row { visible: root.capture.mode !== "colour"; spacing: Theme.space2; KeyCaps { keys: "Enter" } Say { text: "whole screen" } }
            Row { visible: root.last !== null; spacing: Theme.space2; KeyCaps { keys: "R" } Say { text: "last region" } }
            Row { spacing: Theme.space2; KeyCaps { keys: "Tab" } Say { text: "next" } }
            Row { spacing: Theme.space2; KeyCaps { keys: "Esc" } Say { text: "cancel" } }
        }
    }
}
