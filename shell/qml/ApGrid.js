// The layout of the Aperture grid (Aperture.qml), as plain functions over a list of tiles
// { id, x, y, w, h }, in cells. The grid has a fixed number of columns and grows downwards as
// far as it must. Its rules, the ones dashboards with tiles share (react-grid-layout, Gridstack):
// - a tile never overlaps another;
// - the tile that is dragged or resized takes its place, and what it covers moves down out of
//   the way, as little as it must;
// - then everything rises as far as it can (no holes stay above a tile), keeping the order;
// - sizes come in whole cells, inside the tile's own minimum and maximum.
// Nothing here knows QML; the tests run it with node (packages/shell-tests or by hand).
.pragma library

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

function overlaps(a, b) {
    return a.id !== b.id && a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

function copy(layout) { return layout.map(t => Object.assign({}, t)) }

/// Top to bottom, then left to right: the order tiles rise in
function sorted(layout) {
    return layout.slice().sort((a, b) => a.y - b.y || a.x - b.x)
}

/// Every tile as high as it can go; `fixed` (an id) stays where it is
function compact(layout, fixed) {
    const out = []
    const pinned = layout.filter(t => t.id === fixed)
    for (const t of pinned) out.push(Object.assign({}, t))
    for (const t of sorted(layout)) {
        if (t.id === fixed) continue
        const n = Object.assign({}, t)
        while (n.y > 0 && !out.some(o => overlaps(Object.assign({}, n, { y: n.y - 1 }), o))) n.y--
        // Pushed down by the pinned one when it lands on it
        while (out.some(o => overlaps(n, o))) n.y++
        out.push(n)
    }
    // In the order they came, so a Repeater keeps its delegates
    return layout.map(t => out.find(o => o.id === t.id))
}

/// Moves everything `moved` covers down, and whatever that covers, until nothing overlaps
function pushDown(layout, moved) {
    const out = copy(layout)
    const queue = [out.find(t => t.id === moved)]
    let guard = 0
    while (queue.length > 0 && guard++ < 1000) {
        const a = queue.shift()
        for (const b of out) {
            if (overlaps(a, b) && b.id !== moved) {
                b.y = a.y + a.h
                queue.push(b)
            }
        }
    }
    return out
}

/// The tile with id to (x, y), kept inside the columns
function move(layout, id, x, y, columns) {
    const out = copy(layout)
    const t = out.find(t => t.id === id)
    if (!t) return out
    t.x = clamp(Math.round(x), 0, columns - t.w)
    t.y = Math.max(0, Math.round(y))
    return compact(pushDown(out, id), id)
}

/// The tile with id to w × h cells, inside its limits and the columns
function resize(layout, id, w, h, columns) {
    const out = copy(layout)
    const t = out.find(t => t.id === id)
    if (!t) return out
    t.w = clamp(Math.round(w), t.minW || 1, Math.min(t.maxW || columns, columns - t.x))
    t.h = clamp(Math.round(h), t.minH || 1, t.maxH || 12)
    return compact(pushDown(out, id), id)
}

/// The first place where a tile of w × h fits, from the top left
function free(layout, w, h, columns) {
    for (let y = 0; y < 200; y++)
        for (let x = 0; x + w <= columns; x++) {
            const probe = { id: "\u0000probe", x: x, y: y, w: w, h: h }
            if (!layout.some(t => overlaps(probe, t))) return { x: x, y: y }
        }
    return { x: 0, y: rows(layout) }
}

/// How many rows the layout takes
function rows(layout) {
    return layout.reduce((m, t) => Math.max(m, t.y + t.h), 0)
}

/// A layout that is sound: inside the columns, without overlaps, risen as far as it goes
function settle(layout, columns) {
    let out = copy(layout).map(t => {
        t.w = clamp(t.w, t.minW || 1, Math.min(t.maxW || columns, columns))
        t.h = clamp(t.h, t.minH || 1, t.maxH || 12)
        t.x = clamp(t.x, 0, columns - t.w)
        t.y = Math.max(0, t.y)
        return t
    })
    // Overlaps resolve in reading order: the later one goes below
    const placed = []
    for (const t of sorted(out)) {
        while (placed.some(p => overlaps(t, p))) t.y++
        placed.push(t)
    }
    out = out.map(t => placed.find(p => p.id === t.id))
    return compact(out, null)
}

if (typeof module !== "undefined") module.exports = { overlaps, compact, pushDown, move, resize, free, rows, settle }
