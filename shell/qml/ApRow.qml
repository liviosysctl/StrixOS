// One row of a list in a note: a code or a time in bold, what it is, and in small slanted print
// what belongs to it. With `check` a box before it ticks it off.
//   ApRow { code: "Tue 17:00"; codeWidth: 96; text: "Laundry"; end: "until 17:45" }
import QtQuick
import Aperture

Item {
    id: row

    property string code
    property string text
    property string end
    property bool check: false
    /// It is happening now
    property bool now: false
    /// The room of the first column, where rows stand under each other as a list
    property real codeWidth: 0
    property real size: 17
    signal ticked()

    width: parent ? parent.width : 0
    height: ApStyle.px(size * 1.65)

    // A tile of the sign: under the pointer it shows the tick it would get, pressed it lights
    ApIcon {
        id: box
        property bool done: false
        visible: row.check
        anchors.verticalCenter: parent.verticalCenter
        size: ApStyle.px(row.size * 1.06)
        lamp: done ? "done" : "lit"
        symbol: done || hover.hovered ? "check" : ""
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: { box.done = true; leave.start() } }
        Timer { id: leave; interval: 220; onTriggered: row.ticked() }
    }
    ApText {
        id: codeLabel
        visible: row.code !== ""
        x: row.check ? box.width + ApStyle.px(12) : 0
        anchors.verticalCenter: parent.verticalCenter
        kind: "code"
        size: row.size * 0.88
        font.weight: Font.Bold
        color: ApStyle.inkSoft
        text: row.code
    }
    ApText {
        id: label
        x: (row.check ? box.width + ApStyle.px(12) : 0) + (codeLabel.visible ? Math.max(row.codeWidth, codeLabel.width) + ApStyle.px(14) : 0)
        width: Math.min(implicitWidth, parent.width - x - (endLabel.visible ? endLabel.width + ApStyle.px(14) : 0))
        anchors.verticalCenter: parent.verticalCenter
        size: row.size
        font.weight: row.now ? Font.Bold : Font.Normal
        text: row.text
    }
    ApText {
        id: endLabel
        // What it is goes before what belongs to it
        visible: row.end !== "" && label.implicitWidth + implicitWidth + ApStyle.px(14) <= row.width - label.x
        x: label.x + label.width + ApStyle.px(14)
        anchors.baseline: label.baseline
        kind: "legal"
        size: row.size * 0.82
        color: ApStyle.inkSoft
        text: row.end
    }
}
