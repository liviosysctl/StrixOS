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

    Rectangle {
        visible: root.marks.length > 0
        x: root.start
        y: 36
        width: root.reach + 40
        height: Theme.lineHair
        color: Theme.borderStrong
    }
    Rectangle { visible: root.marks.length > 0; x: root.start; y: 36 - Theme.space1; width: Theme.lineBold; height: 2 * Theme.space1; color: Theme.textMuted }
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
