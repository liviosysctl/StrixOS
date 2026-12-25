// The leaders of the notes of the slide: from each note to what it is about on the drawing of
// the building (ApScene), one run across and one up or down, ending in a dot at its place.
// Across first, unless that would cross another leader or run over the name of a machine or of
// a room and up or down first would not: both are as long. To a place straight over the note
// it goes from the upper edge of the note, not through its words. While the notes are arranged
// (`arranging`) they draw back into their dot, and grow out of it again when that is done.
// A new one is drawn from its note to its place at an even speed, as the slides of the films draw
// their dotted paths, and its dot comes when it arrives.
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: lines

    /// Where they begin: [{ kind, x, y, to }] (`to`, where there is one: anywhere from x to there,
    /// along the rule of a note), and the places on the drawing by their kind: a point,
    /// or several, of which a note takes the nearest; both in this item's coordinates
    property var given: []
    property var marks: ({})
    /// What they should not run over: outlines as lists of points ({ x, y })
    property var names: []
    /// The notes themselves, as rectangles: a leader never runs through the words of one
    property var blocks: []
    /// The longest leader: a note further from its place than this gets none, and the place says
    /// what it is about by itself
    property real most: 0
    property bool arranging: false
    /// Of several places of a kind, the one taken: { kind: place }
    readonly property var taken: {
        const out = {}
        for (const r of routes) out[r.kind] = r.place
        return out
    }

    /// The leaders last given, kept while they draw back (the sheet gives none meanwhile)
    property var kept: []
    onGivenChanged: if (given.length > 0 || !arranging) kept = given
    /// How far they reach, from 0 (in their dot) to 1
    property real reach: 1
    onArrangingChanged: {
        reachTo.stop()
        reachTo.to = arranging ? 0 : 1
        reachTo.duration = arranging ? 200 : 240
        reachTo.easing.type = arranging ? Easing.InCubic : Easing.OutCubic
        reachTo.start()
    }
    NumberAnimation { id: reachTo; target: lines; property: "reach" }

    /// Each leader as its three points: a at the note, c the corner, b the place. Laid anew once
    /// when something they hang on has changed, however many of them have in that moment
    property var routes: []
    readonly property var asked: [kept, marks, names, blocks, most]
    onAskedChanged: again.restart()
    Timer { id: again; interval: 0; onTriggered: lines.routes = lines.lay() }
    Component.onCompleted: routes = lay()

    function runs(r) { return [[r.a, r.c], [r.c, r.b]] }
    /// Two runs cross where one is level, the other upright and each passes the other
    function cross(p, q) {
        const level = s => s[0].y === s[1].y, lo = (s, k) => Math.min(s[0][k], s[1][k]), hi = (s, k) => Math.max(s[0][k], s[1][k])
        if (level(p) === level(q)) return false
        const h = level(p) ? p : q, v = level(p) ? q : p
        return v[0].x > lo(h, "x") && v[0].x < hi(h, "x") && h[0].y > lo(v, "y") && h[0].y < hi(v, "y")
    }
    function lay() {
        const box = (p, q, e) => ({ x: Math.min(p.x, q.x) - e, y: Math.min(p.y, q.y) - e, width: Math.abs(q.x - p.x) + 2 * e, height: Math.abs(q.y - p.y) + 2 * e })
        const over = (r, name) => Grid.meets(r, name.around) && Grid.convexMeet([{ x: r.x, y: r.y }, { x: r.x + r.width, y: r.y }, { x: r.x + r.width, y: r.y + r.height }, { x: r.x, y: r.y + r.height }], name.points)
        const within = (p, r) => p.x >= r.x - 1 && p.x <= r.x + r.width + 1 && p.y >= r.y - 1 && p.y <= r.y + r.height + 1
        // How long a run is inside a rectangle
        const shared = (s, r) => {
            const w = Math.min(s.x + s.width, r.x + r.width) - Math.max(s.x, r.x), h = Math.min(s.y + s.height, r.y + r.height) - Math.max(s.y, r.y)
            return w > 0 && h > 0 ? Math.max(w, h) : 0
        }
        const written = names.map(n => {
            const xs = n.map(p => p.x), ys = n.map(p => p.y), x = Math.min(...xs), y = Math.min(...ys)
            return { points: n, around: { x: x, y: y, width: Math.max(...xs) - x, height: Math.max(...ys) - y } }
        })
        const out = []
        // The ones with one place first: those with several can go round them
        const order = kept.map((a, i) => ({ a: a, i: i, at: marks[a.kind] })).filter(o => o.at).sort((p, q) => Array.isArray(p.at) - Array.isArray(q.at))
        for (const o of order) {
            let best = null
            for (const to of Array.isArray(o.at) ? o.at : [o.at]) {
                // Along a rule from the place straight over or under what it is about, or from the
                // end that is nearer to it
                const a = { x: o.a.to > o.a.x ? Math.max(o.a.x, Math.min(o.a.to, to.x)) : o.a.x, y: o.a.y }
                const far = Math.abs(to.x - a.x) + Math.abs(to.y - a.y)
                if (far > most) continue
                const b = { x: to.x, y: to.y }
                // The name it points at is not in its way
                const way = written.filter(n => !over(box(b, b, 1), n))
                // Across first: of two that are as good, the first is taken
                const ways = [{ a: a, c: { x: b.x, y: a.y }, more: 0 }, { a: a, c: { x: a.x, y: b.y }, more: 0 }]
                // A note's leader begins at its last line. To a place straight over the note both
                // would run up through the words: then it may leave at the upper edge instead,
                // with no corner. Down there are no words in the way, only the room of the note
                const own = blocks.find(k => within(a, k))
                if (own && b.y < own.y && b.x > own.x && b.x < own.x + own.width) ways.push({ a: { x: b.x, y: own.y }, c: { x: b.x, y: own.y }, more: 4 })
                for (const w of ways) {
                    const r = { kind: o.a.kind, place: to, a: w.a, b: b, c: w.c }, mine = runs(r).map(s => box(s[0], s[1], 1))
                    // Never through another note; in its own it may run along the words it begins at,
                    // but counts how far it runs up or down across the lines
                    const cost = w.more + (runs(r).some(p => out.some(q => runs(q).some(s => cross(p, s)))) ? 100 : 0)
                        + blocks.reduce((n, k) => n + mine.reduce((m, s) => m + (within(a, k) ? (s.height > s.width ? shared(s, k) / ApStyle.px(8) : 0) : shared(s, k) > ApStyle.px(8) ? 40 : 0), 0), 0)
                        + way.filter(n => mine.some(m => over(m, n))).length + 3 * far / Math.max(1, most)
                    if (!best || cost < best.cost - 1e-6) best = { cost: cost, r: r, i: o.i }
                }
            }
            if (best) { best.r.i = best.i; out.push(best.r) }
        }
        return out.sort((p, q) => p.i - q.i)
    }
    // Drawn as plain lines, so that nothing the size of the slide is painted anew when one moves
    Repeater {
        model: lines.routes.length
        Item {
            id: one
            required property int index
            readonly property var r: lines.routes[index] || { a: { x: 0, y: 0 }, b: { x: 0, y: 0 }, c: { x: 0, y: 0 } }
            readonly property real first: Math.abs(r.c.x - r.a.x) + Math.abs(r.c.y - r.a.y)
            readonly property real second: Math.abs(r.b.x - r.c.x) + Math.abs(r.b.y - r.c.y)
            property real grown: 0
            NumberAnimation on grown { from: 0; to: 1; duration: ApStyle.ms(500) }
            readonly property real drawn: (first + second) * Math.min(lines.reach, grown)
            component Run: Rectangle {
                property var from
                property var to
                /// How much of it is drawn, from 0 to 1
                property real part: 1
                readonly property bool level: from.y === to.y
                /// A run that is whole reaches round the corner, so that none is left open
                readonly property real long: (Math.abs(to.x - from.x) + Math.abs(to.y - from.y)) * part + (part >= 1 && turns ? ApStyle.leader / 2 : 0)
                property bool turns: false
                visible: long > 0
                antialiasing: true
                color: ApStyle.rule
                x: level ? (to.x > from.x ? from.x : from.x - long) : from.x - width / 2
                y: level ? from.y - height / 2 : (to.y > from.y ? from.y : from.y - long)
                width: level ? long : ApStyle.leader
                height: level ? ApStyle.leader : long
            }
            Run { from: one.r.a; to: one.r.c; turns: one.second > 0; part: one.first > 0 ? Math.min(1, one.drawn / one.first) : 0 }
            Run { from: one.r.c; to: one.r.b; part: one.second > 0 ? Math.max(0, Math.min(1, (one.drawn - one.first) / one.second)) : 0 }
            // It ends in a dot on what it is about
            Rectangle {
                visible: lines.reach >= 1 && one.grown >= 1
                x: one.r.b.x - width / 2
                y: one.r.b.y - height / 2
                width: ApStyle.dot; height: width; radius: width / 2
                antialiasing: true
                color: ApStyle.rule
            }
        }
    }
}
