// What fills the disk as one bar, the parts beside each other and the free room at the end, and
// under it what each part is. A part under the pointer lights up with its name.
import QtQuick
import Strix

Item {
    id: root

    /// [{ name, bytes, room }] in the order of the bar (SettingsUse)
    property var parts: []
    /// The whole disk, what is used of it and what can still be written, in bytes
    property real size: 1
    property real used: 0
    property real free: 0
    property bool measuring: false
    /// Turns bytes into words
    property var words: n => String(n)
    property int at: -1

    // Steps of the one tone the theme writes in: told apart by their light and by the order
    readonly property var tones: [0.86, 0.62, 0.44, 0.3, 0.18]
    function tone(index) { return Theme.alpha(Theme.text, root.tones[Math.min(index, root.tones.length - 1)]) }

    implicitHeight: body.height + 2 * Theme.space4

    Column {
        id: body
        x: Theme.space4
        y: Theme.space4
        width: parent.width - 2 * Theme.space4
        spacing: Theme.space4

        Item {
            width: parent.width
            height: figure.height
            Label { id: figure; textStyle: "title"; text: root.words(root.free) + " free" }
            Label {
                anchors.right: parent.right
                anchors.baseline: figure.baseline
                color: Theme.textMuted
                text: Math.round(100 * root.used / root.size) + "% used"
            }
        }

        Rectangle {
            id: bar
            width: parent.width
            height: Theme.space4
            radius: Theme.radiusSm
            color: Theme.surfaceSunken
            border.width: Theme.lineHair
            border.color: Theme.border
            Row {
                x: 2
                y: 2
                height: parent.height - 4
                spacing: 2
                Repeater {
                    // Until it is measured, what is used is one part
                    model: root.parts.length > 0 ? root.parts : [{ name: "Used", room: root.used }]
                    Rectangle {
                        required property var modelData
                        required property int index
                        width: Math.max(2, Math.round((bar.width - 4) * modelData.room / root.size) - 2)
                        height: parent.height
                        radius: 2
                        color: root.parts.length > 0 ? root.tone(index) : Theme.alpha(Theme.text, 0.44)
                        opacity: root.at < 0 || root.at === index ? 1 : 0.4
                        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                        HoverHandler { onHoveredChanged: root.at = hovered ? index : root.at === index ? -1 : root.at }
                    }
                }
            }
        }

        Label {
            visible: root.parts.length === 0
            textStyle: "caption"
            color: Theme.textMuted
            text: root.measuring ? "Measuring what takes the room" : " "
        }
        Grid {
            visible: root.parts.length > 0
            width: parent.width
            columns: width > 440 ? 2 : 1
            columnSpacing: Theme.space6
            rowSpacing: Theme.space2
            Repeater {
                model: root.parts
                Item {
                    id: part
                    required property var modelData
                    required property int index
                    width: (parent.width - (parent.columns - 1) * Theme.space6) / parent.columns
                    height: name.height
                    opacity: root.at < 0 || root.at === index ? 1 : 0.4
                    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                    Rectangle { id: mark; anchors.verticalCenter: parent.verticalCenter; width: Theme.space2; height: width; radius: 2; color: root.tone(part.index) }
                    Label { id: name; x: mark.width + Theme.space2; text: part.modelData.name }
                    Label { anchors.right: parent.right; color: Theme.textMuted; text: root.words(part.modelData.bytes) }
                    HoverHandler { onHoveredChanged: root.at = hovered ? part.index : root.at === part.index ? -1 : root.at }
                }
            }
        }
    }
}
