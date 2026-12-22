// Where a note about a machine of the building stands (ApSceneMark, ApSceneFault): outside the
// building, clear of what else is on the slide, with its machine straight under or over its
// words where there is such a place; else as near as it can; and where the slide is full, over
// the building (`clear` is false then).
// It is looked for once when something it depends on has changed, not once for every change:
// while the sheet opens, a dozen of them come in the same moment.
//   ApPlace { id: place; scene: scene; box: seat; wide: 200; high: 60; others: [] }
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: place

    required property var scene
    /// The machine: { u, v, top }, or null
    property var box: null
    property real wide: 0
    property real high: 0
    /// Rectangles of the slide it keeps clear of besides what the sheet names (`scene.taken`)
    property var others: []

    /// The place, in the coordinates of the drawing, and what is true of it
    property rect spot: Qt.rect(0, 0, wide, high)
    property bool straight: false
    property bool above: false
    property bool clear: false

    readonly property var asked: !scene ? [] : [box, wide, high, others, scene.plan, scene.taken, scene.bounds, scene.grid, scene.x, scene.y]
    onAskedChanged: again.restart()
    Timer { id: again; interval: 0; onTriggered: place.find() }
    Component.onCompleted: find()

    readonly property real air: ApStyle.px(14)
    function find() {
        if (!scene || !box || wide <= 0) return
        const p = { x: scene.x + box.top.x, y: scene.y + box.top.y }, b = scene.bounds
        const set = (x, y, how) => {
            spot = Qt.rect(x - scene.x, y - scene.y, wide, high)
            straight = !!how.straight; above = !!how.above; clear = !!how.clear
        }
        if (scene.grid && scene.plan.rooms.length > 0) {
            const taken = scene.taken.concat(others), house = scene.ground.map(q => ({ x: scene.x + q.x, y: scene.y + q.y }))
            // Straight over it: its leader drops from anywhere between its first word and its last
            const under = [0, 0.25, 0.5, 0.75, 1].map(f => p.x - ApStyle.px(10) - f * (wide - ApStyle.px(20))).filter(x => x >= b.x && x + wide <= b.x + b.width)
            for (const up of [true, false]) {
                let best = null, near = null
                // Over the building's own field first, so its words do not begin among the notes
                // beside it
                for (const inner of [true, false]) {
                    for (const x of under) {
                        if (best || inner && (x < scene.x + air || x + wide > scene.x + scene.width - air)) continue
                        const y = free(x, up, p.y + (up ? -high - ApStyle.px(30) : ApStyle.px(30)), house, taken)
                        if (y !== null && (!near || (up ? y > near.y : y < near.y))) near = { x: x, y: y }
                    }
                    best = near
                }
                if (best) return set(best.x, best.y, { straight: true, above: up, clear: true })
                // Further to the side over the building, before it goes below: a leader from there
                // runs through the rooms in front
                let least = Infinity
                for (let x = b.x; x + wide <= b.x + b.width; x += ApStyle.px(12)) {
                    const y = free(x, up, up ? Infinity : -Infinity, house, taken)
                    if (y === null || (up ? y + high > p.y : y < p.y)) continue
                    const far = Grid.reach(p, { x: x, y: y, width: wide, height: high })
                    if (far < least) { least = far; best = { x: x, y: y } }
                }
                if (best) return set(best.x, best.y, { above: up, clear: true })
            }
        }
        const at = scene.noteAt(box.top, wide, high, box, others)
        set(scene.x + at.x, scene.y + at.y, { above: at.y < box.top.y })
    }
    /// The free place at x nearest to the building over it (`up`) or under it, starting at y:
    /// past the building at once, then past one thing after the other that is in the way
    function free(x, up, y, house, taken) {
        const b = scene.bounds, x0 = x - air, x1 = x + wide + air
        // How far the building reaches there: its outline is convex
        let top = Infinity, foot = -Infinity
        for (let i = 0; i < house.length; i++) {
            const p = house[i], q = house[(i + 1) % house.length]
            const lo = Math.max(x0, Math.min(p.x, q.x)), hi = Math.min(x1, Math.max(p.x, q.x))
            if (lo > hi) continue
            for (const at of [lo, hi]) {
                const h = p.x === q.x ? p.y : p.y + (q.y - p.y) * (at - p.x) / (q.x - p.x)
                top = Math.min(top, h, p.x === q.x ? q.y : h); foot = Math.max(foot, h, p.x === q.x ? q.y : h)
            }
        }
        y = up ? Math.min(y, top - air - high, b.y + b.height - high) : Math.max(y, foot + air, b.y)
        for (let n = 0; n <= taken.length; n++) {
            if (up ? y < b.y : y + high > b.y + b.height) return null
            const r = { x: x, y: y, width: wide, height: high }
            const t = taken.find(o => Grid.meets(o, r, air))
            if (!t) return y
            y = up ? t.y - air - high : t.y + t.height + air
        }
        return null
    }
}
