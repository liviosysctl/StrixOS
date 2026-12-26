// What fills the disk as strokes, the parts beside each other and the free room at the end, and
// under them what each part is. A part under the pointer lights up with its name.
import QtQuick
import Strix

Item {
    id: root

    /// [{ name, bytes, room }] in the order of the strokes (SettingsUse)
    property var parts: []
    /// The whole disk, what is used of it and what can still be written, in bytes
    property real size: 1
    property real used: 0
    property real free: 0
    property bool measuring: false
    /// Turns bytes into words
    property var words: n => String(n)
    property int at: -1

    // The first has the colour of the picture, the next one its partner, the others are steps of the light. The order
    // and the words under them tell them apart as well
    readonly property var tones: [Theme.accentText, Theme.second, Theme.alpha(Theme.light, 0.72), Theme.alpha(Theme.light, 0.45), Theme.alpha(Theme.light, 0.27)]
    function tone(index) { return root.tones[Math.min(index, root.tones.length - 1)] }

    /// The strokes the whole disk has, and from which to which each part goes: at least one is its own
    readonly property int strokes: Math.max(1, Math.round((width - 4) / 6))
    readonly property var spans: {
        const out = []
        let sum = 0, from = 0
        // Until it is measured, what is used is one part
        for (const p of root.parts.length > 0 ? root.parts : [{ room: root.used }]) {
            sum += p.room
            const to = Math.max(from + 1, Math.round(root.strokes * sum / root.size))
            out.push({ from: from, to: to })
            from = to
        }
        return out
    }

    implicitHeight: body.height + 2 * Theme.space4

    Column {
        id: body
        y: Theme.space4
        width: parent.width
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

        Item {
            id: bar
            width: parent.width
            height: Theme.space5
            Ruler { anchors.fill: parent; still: 1; high: -0.1 }
            Repeater {
                model: root.spans
                Ruler {
                    id: part
                    required property var modelData
                    required property int index
                    anchors.fill: parent
                    still: 1
                    // Between two strokes: it is always whole ones that are lit
                    low: (modelData.from - 0.5) / root.strokes
                    high: (modelData.to - 0.5) / root.strokes
                    ink: root.parts.length > 0 ? root.tone(index) : Theme.alpha(Theme.light, 0.52)
                    dim: "transparent"
                    opacity: root.at < 0 || root.at === index ? 1 : 0.4
                    Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                    Item {
                        x: part.width * part.low
                        width: part.width * (part.high - part.low)
                        height: parent.height
                        HoverHandler { onHoveredChanged: root.at = hovered ? part.index : root.at === part.index ? -1 : root.at }
                    }
                }
            }
        }

        WaitRows {
            visible: root.parts.length === 0 && root.measuring
            width: parent.width
            text: "Measuring what takes the room"
            rows: 3
            row: Theme.space5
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
