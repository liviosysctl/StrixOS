// How much of the subscription is used, of the five hours and of the week. Enlarged one sees how it went and what
// used most.
pragma ComponentBehavior: Bound
import QtQuick
import Strix
import "WorkshopWords.js" as Words

Item {
    id: root
    property WorkshopTile tile
    readonly property var of: WorkshopStore.usage
    /// Once its time is over a figure says nothing any more: nobody has used anything since it was said
    function share(part) { return !part ? NaN : part.resets && part.resets * 1000 < WorkshopStore.now ? 0 : part.used / 100 }
    readonly property real hours: share(of?.hours)
    readonly property real week: share(of?.week)
    function back(part) { return !part?.resets || part.resets * 1000 < WorkshopStore.now ? "" : "Full again " + (Words.nights(WorkshopStore.now, part.resets * 1000) === 0 ? "at" : Words.day(part.resets * 1000, WorkshopStore.now) + ",") + " " + Words.hour(part.resets * 1000) }
    readonly property var way: of?.way ?? []
    /// What the sessions had of the week, by what each has cost
    readonly property var most: {
        const all = Object.entries(of?.sessions ?? {}).map(([id, s]) => ({ title: WorkshopStore.sessions.find(x => x.id === id)?.title ?? "", cost: s.cost })).sort((a, b) => b.cost - a.cost)
        const sum = all.reduce((s, x) => s + x.cost, 0), named = all.filter(x => x.title !== "").slice(0, 6)
        const out = named.map(x => ({ title: x.title, share: x.cost / sum })), rest = 1 - out.reduce((s, x) => s + x.share, 0)
        return sum <= 0 || named.length === 0 ? [] : rest > 0.005 ? out.concat([{ title: "All others", share: rest }]) : out
    }

    WorkshopHead { text: "Usage"; opacity: root.more; visible: opacity > 0 }
    readonly property real more: Math.max(0, 2.5 * tile.grown - 1.5)

    // On the dashboard: two lines of strokes
    component Line: Item {
        id: line
        property real share
        property string of
        width: (root.tile.place.width - 60 - 2 * Theme.space4) / 2
        height: 62
        Label { y: 9; text: line.of; textStyle: "caption"; color: Theme.textMuted }
        Label { y: 9; anchors.right: parent.right; text: isNaN(line.share) ? "Not known" : Math.round(line.share * 100) + "%"; textStyle: "caption"; color: isNaN(line.share) ? Theme.textFaint : Theme.text }
        Hatch { y: 36; width: parent.width; height: 11; value: isNaN(line.share) ? 0 : line.share; color: Theme.light }
    }
    Row {
        x: Theme.space4
        spacing: Theme.space4
        opacity: Math.max(0, 1 - 2.5 * root.tile.grown)
        visible: opacity > 0
        Line { of: "5 hours"; share: root.hours }
        Line { of: "Week"; share: root.week }
    }

    component Scale: Item {
        id: scale
        property real share
        property string of
        property string back
        width: 250
        height: 222
        Gauge { width: parent.width; height: 200; value: scale.share; label: scale.of }
        Label { anchors.horizontalCenter: parent.horizontalCenter; y: 200; text: scale.back; textStyle: "caption"; color: Theme.textFaint }
    }
    Column {
        x: Theme.space6
        y: 92
        spacing: Theme.space7
        opacity: root.more
        visible: opacity > 0
        Scale { share: root.hours; of: "5 hours"; back: root.back(root.of?.hours) }
        Scale { share: root.week; of: "Week"; back: root.back(root.of?.week) }
    }

    Loader {
        active: root.tile.grown > 0.6
        opacity: root.more
        x: 250 + 2 * Theme.space6 + Theme.space4
        y: 84
        width: Math.min(980, root.tile.full.width - x - Theme.space6)
        sourceComponent: Column {
            id: more
            spacing: Theme.space5
            LineChart {
                visible: root.way.length > 1
                width: more.width
                height: 250
                high: 100
                values: root.way.map(p => p[1])
                figure: v => Math.round(v) + "%"
                // It asks for a point also while there is none
                words: i => root.way[i] ? "of the week, " + Words.when(root.way[i][0], WorkshopStore.now) : ""
                // The first figure of each day
                marks: root.way.map((p, i) => ({ at: i, text: Words.day(p[0], WorkshopStore.now) })).filter((m, i, all) => i === 0 || m.text !== all[i - 1].text)
            }
            Label { visible: !root.of; text: "Claude Code has not said anything yet"; textStyle: "aside" }
            Label { visible: !root.of; width: more.width; text: "It says how much is used after each answer, once its status line is strix-workshop usage."; color: Theme.textMuted; wrapMode: Text.WordWrap }
            Column {
                width: more.width
                visible: root.most.length > 0
                Label { text: "What used most this week"; textStyle: "heading"; height: 38 }
                Repeater {
                    model: root.most
                    Item {
                        id: line
                        required property var modelData
                        width: more.width
                        height: 36
                        Label { width: 250; anchors.verticalCenter: parent.verticalCenter; text: line.modelData.title; elide: Text.ElideRight }
                        Hatch { x: 270; width: parent.width - x - 70; height: 12; anchors.verticalCenter: parent.verticalCenter; value: line.modelData.share / Math.max(0.01, root.most[0].share); color: Theme.light }
                        Label { anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: Math.round(line.modelData.share * 100) + "%"; color: Theme.textMuted }
                    }
                }
            }
        }
    }
}
