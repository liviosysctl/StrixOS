// A figure over the last minute and a half, as the live curve of the design system (GlowLine): lit, with a second one
// quiet behind it where there are two. Its top is a round value just over what is shown, and stands on it: a quiet
// machine shows its small life and not a flat line, and the number says how small it is. While the shell is young
// and has seen little, what there is fills the width and closes up as more comes. The pointer reads any moment.
//   Graph { values: Load.loads; steps: [0.1, 0.25, 0.5, 1]; words: v => Math.round(100 * v) + " %" }
import QtQuick
import Strix

Item {
    id: root

    property var values: []
    /// The curve behind it, as long as `values`
    property var quiet: []
    /// The tops the scale may have, rising; over the last one it follows the values
    property var steps: [0.1, 0.25, 0.5, 1]
    /// Below 1 it lifts what is small, so a trickle still shows beside a flood
    property real bend: 1
    /// How a value is written, and what stands under it while one reads: how long ago it was
    property var words: v => String(v)
    property var told: ago => root.when(ago)
    function when(ago) { return ago < 1 ? "now" : ago + " s ago" }
    /// Seconds between two values
    property real beat: 2
    /// How far the figure over it reaches: where it leaves no room the scale goes without its word
    property real taken: 0

    /// Nothing while it is hidden, as those of the other sizes of a widget are: it is not worked out then
    readonly property var seen: visible ? values.slice(-line.span) : []
    readonly property var behind: visible ? quiet.slice(-line.span) : []
    readonly property real peak: Math.max(0, ...seen, ...behind)
    readonly property real high: {
        for (const s of steps) if (peak <= s * 0.96) return s
        return Math.max(steps[steps.length - 1], peak)
    }
    /// Too low for a scale of its own: only the curve
    readonly property bool scaled: height >= 44

    implicitWidth: 136
    implicitHeight: 48

    Label {
        id: top
        visible: root.scaled && root.values.length > 1 && !line.reading && root.taken + Theme.space4 + implicitWidth <= root.width
        anchors.right: parent.right
        text: root.words(root.high)
        textStyle: "micro"
        color: Theme.textMuted
    }
    GlowLine {
        id: line
        // The word of the scale stands in the air the curve keeps over itself
        y: root.scaled ? top.height - Theme.space2 : 0
        width: parent.width
        height: parent.height - y
        values: root.seen
        quiet: root.behind
        // It takes one step with every beat of the widgets (read/Pulse) and stands between them. Its newest
        // figure stands over it already, and a press is one on the widget
        span: 45
        beat: root.beat * 1000
        wanders: false
        tells: false
        focusPolicy: Qt.NoFocus
        high: root.high
        bend: root.bend
        figure: root.words
        words: root.told
        out: Theme.space4
    }
}
