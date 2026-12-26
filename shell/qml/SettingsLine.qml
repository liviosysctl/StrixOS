// What happens when nobody is at the machine, on one line from now on: dim, lock, screen off, sleep,
// each where its time is. What never happens is not on it.
import QtQuick
import Strix

Item {
    id: root

    /// [{ word, seconds }], 0 seconds for never
    property var steps: []
    /// One for each time, with all that happens then: [{ words, seconds }]
    readonly property var marks: {
        const out = []
        for (const s of root.steps.filter(s => s.seconds > 0).sort((a, b) => a.seconds - b.seconds)) {
            const same = out.find(m => m.seconds === s.seconds)
            if (same) same.words.push(same.words.length > 0 ? s.word.toLowerCase() : s.word)
            else out.push({ words: [s.word], seconds: s.seconds })
        }
        return out
    }
    readonly property real end: root.marks.length > 0 ? root.marks[root.marks.length - 1].seconds : 1
    function label(seconds) {
        const n = seconds < 60 ? seconds : seconds < 3600 ? seconds / 60 : seconds / 3600
        return Number(n.toFixed(1)) + (seconds < 60 ? " s" : seconds < 3600 ? " min" : " h")
    }
    /// Early times stand close together: the root spreads them
    function at(seconds) { return Math.sqrt(seconds / root.end) }

    implicitHeight: root.marks.length > 0 ? 84 : Theme.control + Theme.space3

    readonly property real start: 0
    readonly property real reach: width - 48

    // As bright as the screen is then: dimmed it is darker, switched off it is dark
    readonly property real run: root.width
    function share(name) {
        const step = root.steps.find(s => s.word === name && s.seconds > 0)
        return step ? root.reach * root.at(step.seconds) / root.run : 1
    }
    readonly property real dark: Math.min(root.share("Off"), root.share("Sleep"))
    readonly property real dimmed: Math.min(root.share("Dim"), root.dark)
    component Strokes: Ruler {
        visible: root.marks.length > 0
        x: root.start - 2
        y: 36 - height / 2
        width: root.run + 4
        height: Theme.space3
        still: 1
    }
    Strokes { high: root.dimmed }
    Strokes { low: root.dimmed; high: root.dark; ink: Theme.alpha(Theme.light, 0.42); dim: "transparent" }
    Label {
        x: root.start
        y: root.marks.length > 0 ? 48 : (root.height - height) / 2
        // The first time may stand right after it, its words under the line too
        visible: root.marks.length === 0 || root.reach * root.at(root.marks[0].seconds) > Theme.space8 + Theme.space5
        textStyle: "caption"
        color: Theme.textMuted
        text: root.marks.length > 0 ? "Now" : "Nothing happens by itself"
    }
    Repeater {
        model: root.marks
        Item {
            id: mark
            required property var modelData
            required property int index
            x: root.start + root.reach * root.at(modelData.seconds)
            y: 36
            Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            Rectangle { x: -width / 2; y: -height / 2; width: Theme.space2; height: width; radius: width / 2; color: Theme.text }
            // Word over and under the line in turn, so neighbours do not touch
            Label {
                // Centred on its time, and never past the edge of the page
                x: Math.min(-width / 2, root.width - width - mark.x)
                y: mark.index % 2 === 0 ? Theme.space3 : -Theme.space2 - height
                textStyle: "caption"
                text: mark.modelData.words.join(", ") + ", " + root.label(mark.modelData.seconds)
            }
        }
    }
}
