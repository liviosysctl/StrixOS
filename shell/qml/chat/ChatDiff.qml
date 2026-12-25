// What changed from the version before: the lines that went, the lines that came, and a little of
// what stands around them. The sign says it, the colour only helps.
import QtQuick
import Strix
import "ChatChanges.js" as Changes

ListView {
    id: root

    property string before
    property string after
    readonly property var lines: Changes.changes(root.before, root.after)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    rightMargin: Theme.space5
    topMargin: Theme.space2
    model: root.lines
    delegate: Rectangle {
        id: line
        required property var modelData
        readonly property bool gone: modelData.kind === "gone"
        readonly property bool fresh: modelData.kind === "new"
        width: ListView.view.width - Theme.space5
        height: modelData.kind === "cut" ? 28 : Math.max(22, words.implicitHeight + 4)
        color: line.gone ? Theme.alpha(Theme.error, 0.12) : line.fresh ? Theme.alpha(Theme.success, 0.14) : "transparent"
        Rectangle { visible: line.modelData.kind === "cut"; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.lineHair; color: Theme.border }
        Label { x: Theme.space2; y: 2; font.family: Theme.mono; color: line.gone ? Theme.error : Theme.success; text: line.gone ? "−" : line.fresh ? "+" : "" }
        Text {
            id: words
            x: Theme.space5
            y: 2
            width: parent.width - x - Theme.space2
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            color: line.modelData.kind === "same" ? Theme.textMuted : Theme.text
            font { family: Theme.mono; pixelSize: 12; strikeout: false }
            text: line.modelData.text
        }
    }
}
