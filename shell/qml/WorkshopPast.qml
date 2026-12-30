// The last 50 runs, one stroke each: the longer it took the higher (by the root, or the short ones would vanish), red
// where it found a fault. Enlarged there is a list of them as well.
pragma ComponentBehavior: Bound
import QtQuick
import Strix
import "WorkshopWords.js" as Words

Item {
    id: root
    property WorkshopTile tile
    readonly property var past: WorkshopStore.past.map((r, i) => ({ at: i, secs: (r.end - r.at) / 1000, took: Words.took((r.end - r.at) / 1000), bad: r.result === "failed", tone: r.result === "failed" ? "error" : "", result: { green: "Green", failed: "A fault", stopped: "Stopped", lost: "Broke off" }[r.result], repo: r.name, kind: Words.kind(r.kind), when: Words.day(r.at, WorkshopStore.now) + ", " + Words.hour(r.at) }))
    readonly property real most: Math.max(1, ...past.map(r => r.secs))
    /// The one under the pointer, else the newest
    property int over: -1
    readonly property var of: past[over] ?? past[past.length - 1] ?? null

    WorkshopHead { id: head; text: "Last 50 runs"; note: root.tile.grown < 0.5 || root.past.length === 0 ? "" : (n => n === 0 ? "None found a fault" : n + " found a fault")(root.past.filter(r => r.bad).length) }
    Label {
        x: head.x
        y: head.y + head.height + 2
        width: parent.width - 2 * x
        text: !root.of ? "None yet" : root.of.when + ", " + root.of.took + (root.of.bad ? ", a fault" : "") + (root.tile.grown > 0.5 ? ", " + root.of.repo + " " + root.of.kind.toLowerCase() : "")
        textStyle: "caption"
        color: root.of?.bad ? Theme.error : Theme.textMuted
        elide: Text.ElideRight
    }
    Row {
        id: bars
        x: head.x
        y: head.y + head.height + 32
        width: parent.width - 2 * x
        layoutDirection: Qt.RightToLeft
        height: root.tile.mix(root.tile.place.height - y - Theme.space4, Math.min(230, root.height * 0.32))
        Repeater {
            model: root.past.length
            Item {
                id: bar
                required property int index
                // The newest one stands at the right
                readonly property int place: root.past.length - 1 - index
                readonly property var modelData: root.past[place] ?? { secs: 0, bad: false }
                width: bars.width / 50
                height: bars.height
                HoverHandler { id: over; onHoveredChanged: if (hovered) root.over = bar.place; else if (root.over === bar.place) root.over = -1 }
                Rectangle {
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                    width: Math.max(3, Math.min(12, parent.width * 0.52))
                    height: Math.max(6, Math.sqrt(bar.modelData.secs / root.most) * bars.height)
                    radius: Math.min(3, width / 2)
                    color: bar.modelData.bad ? Theme.error : over.hovered ? Theme.light : Theme.alpha(Theme.light, 0.45)
                    Behavior on color { ColorAnimation { duration: Theme.durFast } }
                }
            }
        }
    }
    Loader {
        active: root.tile.grown > 0.6
        anchors { fill: parent; topMargin: bars.y + bars.height + Theme.space5; leftMargin: head.x - Theme.space3; rightMargin: head.x - Theme.space3; bottomMargin: Theme.space3 }
        opacity: Math.max(0, 2.5 * root.tile.grown - 1.5)
        sourceComponent: Table {
            clip: true
            columns: [{ title: "When", role: "when", sort: "at", width: 220 }, { title: "What", role: "repo", width: 150 }, { title: "Which run", role: "kind", fill: true }, { title: "Took", role: "took", sort: "secs", numeric: true, width: 130 }, { title: "Result", role: "result", tone: "tone", width: 150 }]
            model: root.past.slice().reverse()
        }
    }
}
