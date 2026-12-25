// The day as a rail with what is on it: the picture (ApProp3D), the hours under it, and over
// the blocks of what runs and comes their names, each at the end of a leader from its block.
// The names are laid out for any number of appointments: on as many lines as they need, none
// on another, no leader through a name, nothing past the edge. Where that takes more height
// than there is, fewer are named (`fit`), and the note tells the others.
//   ApDayRail { id: rail; day: base; plan: got }      got = rail.fit(3, width, height, 0.7)
import QtQuick

Item {
    id: rail

    /// Whose day it is (ApDayBase)
    required property var day
    /// How it is laid out: what `fit` gave, or null for nothing
    property var plan: null
    /// Whom the names are for: what runs and comes, or also what is over
    property var shown: day.running.concat(day.coming)
    /// The size of a name, whether its hours stand under it, and the longest one
    property real size: 15
    property bool timed: false
    property real longest: 190
    property int turn: 0
    readonly property real lineHigh: ApStyle.px(size + (timed ? size * 0.95 + 4 : 4))
    /// Where whoever stands at now has their head, for the leader from the note's words
    readonly property point keeper: plan ? Qt.point(plan.keeper.x, plan.picture + plan.keeper.y) : Qt.point(0, 0)
    readonly property bool stands: picture.stands

    height: plan ? plan.picture + plan.high + ApStyle.px(timed ? 20 : 16) : 0

    ApPropView {
        id: view
        kind: "rail"
        dayFrom: rail.day.from
        dayTo: rail.day.to
        hour: rail.day.nowAt
        blocks: rail.day.timed
    }
    TextMetrics { id: measure; font: probe.font }
    ApText { id: probe; visible: false; kind: "title"; size: rail.size }
    /// How wide a text of a name is; kept, since a layout asks for the same ones over and over
    property var known: ({})
    Connections { target: probe; function onFontChanged() { rail.known = {} } }
    function wide(text) {
        if (known[text] === undefined) { measure.text = text; known[text] = Math.ceil(measure.advanceWidth) + 2 }
        return Math.min(ApStyle.px(longest), known[text])
    }
    function span(e) { return day.hour(e.start) + " to " + day.hour(e.end) }

    /// How it stands with the first `names` of those shown named, `width` wide and at most
    /// `height` high: { names, high, picture, keeper, spots }, or null where that does not go
    function fit(names, width, height, least) {
        for (const part of [1, 0.88, 0.76, 0.66, 0.57].filter(p => p >= least)) for (const lift of timed ? [30, 18] : [20, 9]) {
            const high = Math.round(width * view.tall * part), foot = ApStyle.px(timed ? 20 : 16)
            if (high < ApStyle.px(60)) break
            view.width = width
            view.height = high
            const free = height - high - foot, spots = place(shown.slice(0, names), width, free, ApStyle.px(lift))
            if (!spots) continue
            // The names stand over the picture, or in its own empty upper edge
            const top = spots.length > 0 ? Math.min(...spots.map(s => s.y)) : view.keeper.y - ApStyle.px(8)
            return { names: names, high: high, picture: Math.round(Math.max(-ApStyle.px(6), -top)), keeper: view.keeper, spots: spots }
        }
        return null
    }
    /// Where each name goes over a picture that has `free` above it: { x, y, w, at, title } in
    /// its coordinates, `at` the top of its block; or null. On as few lines as it takes, the
    /// lowest `lift` over the highest block: the name ends at its leader, begins there or lies
    /// over it, on the lowest line that is free
    function place(list, width, free, lift) {
        if (list.length === 0) return free >= 0 ? [] : null
        const gap = ApStyle.px(12), near = ApStyle.px(7), line = lineHigh
        const keeper = view.keeper, body = 11 * view.k + ApStyle.px(4)
        // The leader stands on the middle of its block, or further along it where whoever stands
        // at now is in the way. A block they cover altogether has no name: the sentence says
        // what runs
        const things = list.map(e => {
            const block = view.laid[day.timed.indexOf(e)]
            const at = [0.5, 0.8, 0.2].map(s => view.blockTop(block, s)).find(p => Math.abs(p.x - keeper.x) > body + near)
            return { e: e, at: at, w: Math.max(wide(e.title), timed ? wide(span(e)) : 0) }
        }).filter(t => t.at).sort((a, b) => a.at.x - b.at.x)
        if (things.length === 0) return free >= 0 ? [] : null
        const floor = Math.min(...things.map(t => t.at.y)) - lift
        const most = Math.floor((free + floor) / line)
        for (let lines = 1; lines <= Math.min(most, things.length + 1); lines++) {
            let tries = 240
            const put = []
            const clear = (t, x, n) => {
                const y = floor - n * line, right = x + t.w
                // Clear of whoever stands at now, and of the leader down to them
                const beside = y > keeper.y - 6 * view.k ? body : near
                if (right > keeper.x - beside && x < keeper.x + beside) return false
                return put.every(o => {
                    if (o.n === n && x < o.x + o.w + gap && right > o.x - gap) return false
                    // Its leader passes the lines under its own, theirs those under theirs
                    if (o.n < n && t.at.x > o.x - near && t.at.x < o.x + o.w + near) return false
                    return !(o.n > n && o.at.x > x - near && o.at.x < right + near)
                })
            }
            const next = i => {
                if (i === things.length) return true
                const t = things[i]
                for (let n = 0; n < lines; n++) for (const share of [1, 0, 0.5, 0.75, 0.25]) {
                    if (tries-- < 0) return false
                    const x = Math.max(0, Math.min(width - t.w, t.at.x - share * t.w + (share === 1 ? 1 : share === 0 ? -1 : 0) * ApStyle.px(2)))
                    if (t.at.x < x - near || t.at.x > x + t.w + near || !clear(t, x, n)) continue
                    put.push({ x: x, w: t.w, n: n, at: t.at })
                    if (next(i + 1)) return true
                    put.pop()
                }
                return false
            }
            if (next(0)) return put.map((p, i) => ({ x: p.x, y: floor - (p.n + 1) * line, w: p.w, at: p.at, title: things[i].e.title,
                hours: span(things[i].e), over: things[i].e.to <= day.nowAt, end: p.x + p.w / 2 < p.at.x }))
        }
        return null
    }

    ApPropSlot {
        id: picture
        kind: "rail"
        turn: rail.turn
        fits: rail.plan !== null
        y: rail.plan ? rail.plan.picture : 0
        width: rail.width
        height: rail.plan ? rail.plan.high : 0
    }
    Binding { target: picture.item; property: "dayFrom"; value: rail.day.from; when: picture.ready }
    Binding { target: picture.item; property: "dayTo"; value: rail.day.to; when: picture.ready }
    Binding { target: picture.item; property: "hour"; value: rail.day.nowAt; when: picture.ready }
    Binding { target: picture.item; property: "blocks"; value: rail.day.timed; when: picture.ready }
    Binding { target: picture.item; property: "manned"; value: rail.day.signedIn; when: picture.ready }
    Binding { target: picture.item; property: "live"; value: rail.day.ap.open; when: picture.ready }

    // The hours under it, every third
    ApPropView { id: standing; kind: "rail"; width: picture.width; height: picture.height; dayFrom: rail.day.from; dayTo: rail.day.to }
    Repeater {
        model: picture.ready ? Math.floor(rail.day.to / 3) - Math.ceil(rail.day.from / 3) + 1 : 0
        ApText {
            required property int index
            readonly property int hour: (Math.ceil(rail.day.from / 3) + index) * 3
            readonly property point at: standing.hourAt(hour)
            x: Math.min(rail.width - width, at.x - width / 2)
            y: picture.y + at.y + ApStyle.px(3)
            kind: "legal"
            size: rail.timed ? 16 : 14
            elide: Text.ElideNone
            color: ApStyle.inkSoft
            text: ApStyle.two(hour)
        }
    }
    // The names, each with its leader up from the block to under the words
    Repeater {
        model: rail.plan && picture.ready ? rail.plan.spots : []
        Item {
            id: named
            required property var modelData
            y: picture.y
            opacity: picture.stands ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: ApStyle.ms(240) } }
            ApWire {
                from: Qt.point(named.modelData.at.x, named.modelData.y + rail.lineHigh)
                to: named.modelData.at
            }
            Column {
                x: named.modelData.x
                y: named.modelData.y
                width: named.modelData.w
                ApText {
                    width: parent.width
                    horizontalAlignment: named.modelData.end ? Text.AlignRight : Text.AlignLeft
                    kind: "title"
                    size: rail.size
                    color: named.modelData.over ? ApStyle.inkFaint : ApStyle.ink
                    text: named.modelData.title
                }
                ApText {
                    visible: rail.timed
                    width: parent.width
                    horizontalAlignment: named.modelData.end ? Text.AlignRight : Text.AlignLeft
                    kind: "legal"
                    size: rail.size * 0.8
                    color: named.modelData.over ? ApStyle.inkFaint : ApStyle.inkSoft
                    text: named.modelData.hours
                }
            }
        }
    }
}
