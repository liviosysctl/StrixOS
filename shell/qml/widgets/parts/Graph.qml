// A figure over the last minutes (Trace of the design system) with its scale: the top is a round
// value just over what is shown and stands on a hair line, so a quiet machine shows its small life
// and not a flat line, and the number of the line says how small it is. While the shell is young and has seen
// little, what there is fills the width and closes up as more comes. The pointer reads any moment.
// The number stands on its line, so a machine that works at its top does not strike it out.
//   Graph { values: Load.loads; steps: [0.1, 0.25, 0.5, 1]; words: v => Math.round(100 * v) + " %" }
import QtQuick
import Strix

Item {
    id: root

    property var values: []
    /// The tops the scale may have, rising; over the last one it follows the values
    property var steps: [0.1, 0.25, 0.5, 1]
    /// How a value is written
    property var words: v => String(v)
    property color color: Theme.text
    /// Seconds between two values
    property real beat: 2
    /// At most this many values in the width
    property int most: 60
    property bool reads: true

    readonly property int span: Math.max(8, Math.min(most, values.length))
    /// Nothing while it is hidden, as those of the other sizes of a widget are: it is not worked out then
    readonly property var seen: visible ? values.slice(-span) : []
    /// The unit the figure over it carries: the scale leaves it out then
    property string unit: ""
    /// How far that figure reaches: where it leaves no room the scale goes without its word
    property real taken: 0
    /// What is read under the pointer needs the room of that figure, which steps aside for it (Reading)
    readonly property bool covers: reader.visible && taken + Theme.space2 + reader.implicitWidth > width
    readonly property real peak: Math.max(0, ...seen)
    readonly property real high: {
        for (const s of steps) if (peak <= s * 0.96) return s
        return Math.max(steps[steps.length - 1], peak)
    }
    /// Too low for a scale of its own: only the line
    readonly property bool scaled: height >= 44

    implicitWidth: 136
    implicitHeight: 48

    Label {
        id: top
        visible: root.scaled && root.values.length > 1 && !reader.visible && root.taken + Theme.space2 + implicitWidth <= root.width
        anchors.right: parent.right
        text: { const w = root.words(root.high); return root.unit !== "" && w.endsWith(" " + root.unit) ? w.slice(0, -root.unit.length - 1) : w }
        textStyle: "micro"
        color: Theme.textMuted
    }
    Rectangle {
        visible: root.scaled
        y: top.height + 1
        width: parent.width
        height: Theme.lineHair
        color: Theme.alpha(Theme.text, 0.14)
    }
    Trace {
        id: trace
        y: root.scaled ? top.height - 3 : 0
        // The newest value stands on the edge of the words, not over it
        width: Math.max(0, parent.width - 4)
        height: Math.max(0, parent.height - y)
        values: root.seen
        high: root.high
        span: root.span
        color: root.color
        marker: false
    }
    // The newest value, lit: a dot in the accent on every graph would be a desktop of dots
    Rectangle {
        visible: root.seen.length > 1
        x: Math.round(trace.width) - 2
        y: trace.y + trace.py(root.seen.length ? root.seen[root.seen.length - 1] : 0) - 2.5
        width: 5
        height: 5
        radius: 2.5
        color: Theme.light
        Rectangle { anchors.centerIn: parent; width: 15; height: 15; radius: 7.5; color: Theme.alpha(Theme.light, 0.2) }
    }

    // Under the pointer: the moment, its value and how long ago
    readonly property int at: {
        if (!over.hovered || values.length < 2) return -1
        const i = Math.round(seen.length - 1 - (trace.width - over.point.position.x) / trace.pitch)
        return i >= 0 && i < seen.length ? i : -1
    }
    HoverHandler { id: over; enabled: root.reads }
    Rectangle {
        visible: root.at >= 0
        x: Math.round(trace.px(Math.max(0, root.at)))
        y: trace.y + 4
        width: 1
        height: root.height - y
        color: Theme.alpha(Theme.text, 0.4)
    }
    Rectangle {
        visible: root.at >= 0
        width: 7
        height: 7
        radius: 3.5
        x: Math.round(trace.px(Math.max(0, root.at))) - 3
        y: trace.y + trace.py(root.seen[Math.max(0, root.at)] || 0) - 3.5
        color: Theme.text
        border.width: 1
        border.color: Theme.surface
    }
    Label {
        id: reader
        visible: root.at >= 0 && root.scaled
        anchors.right: parent.right
        text: visible ? root.words(root.seen[root.at]) + (root.at === root.seen.length - 1 ? ", now" : ", " + Math.round((root.seen.length - 1 - root.at) * root.beat) + " s ago") : ""
        textStyle: "micro"
        color: Theme.text
    }
}
