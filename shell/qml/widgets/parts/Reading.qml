// One answer: what it is, small, over its figure. Every widget that tells a number begins with one
// at the upper edge, so the figures of neighbours stand on one line.
//   Reading { width: parent.width; caption: "Processor"; value: "34"; unit: "%"; detail: "20 cores" }
import QtQuick
import Strix

Item {
    id: root

    property string caption
    property string value
    property string unit
    /// A word more, at the right of the caption
    property string detail
    property string textStyle: "emblem"
    /// Something else is read where the figure stands
    property bool aside: false

    /// How far the figure and its unit reach
    readonly property real reach: figure.implicitWidth
    implicitWidth: Math.max(name.implicitWidth, figure.implicitWidth)
    /// The line the figure stands on, the same for every style
    readonly property real line: name.height + Theme.space1 + Math.round(Theme.styles["emblem"].pixelSize * 0.985)
    implicitHeight: line

    Label {
        id: name
        width: Math.min(implicitWidth, parent.width - (more.visible ? Math.min(more.implicitWidth, parent.width / 2) + Theme.space2 : 0))
        elide: Text.ElideRight
        text: root.caption
        textStyle: "caption"
        color: Theme.textMuted
    }
    Label {
        id: more
        anchors.right: parent.right
        visible: root.detail !== ""
        width: Math.min(implicitWidth, parent.width - name.width - Theme.space2)
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        text: root.detail
        textStyle: "caption"
        color: Theme.textMuted
    }
    // Words in place of a number are set smaller, on the same ground line
    Figure {
        id: figure
        y: Math.round(root.line - ground)
        width: parent.width
        value: root.value
        unit: root.unit
        textStyle: root.textStyle
        opacity: root.aside ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    }
}
