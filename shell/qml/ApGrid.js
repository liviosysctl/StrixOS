// The grid of Aperture's slide (ApSheet) and the layout of the notes on it, as plain functions.
//
// The grid: `columns` × `rows` cells over a rectangle of the slide, with the same gutter between
// any two of them. Its lines lie on whole pixels; a thing that stands on it takes whole cells,
// and its upper left corner lies on the cross where two lines meet, its lower right corner one
// gutter before the next cross. So any two things side by side are one gutter apart.
//
// The layout: a list of tiles { id, x, y, w, h } in cells. Its rules, the ones dashboards with
// tiles share (react-grid-layout, Gridstack):
// - a tile never overlaps another;
// - the tile that is dragged or resized takes its place, and what it covers makes room;
// - sizes come in whole cells, inside the tile's own minimum and maximum.
// Given the slide's own things (`blocked`: cells where GLaDOS hangs, the core hangs, the title
// is) and its height in rows, a tile never covers one of them either, and what makes room goes
// to the nearest free place on the slide instead of down below it. A tile dropped on another
// trades places with it where the other fits into the place it left.
//
// The building (ApScene) is not a tile and has no cells of its own: it takes what the notes
// leave. Of every way to draw it on the cells that are free (`house`) it takes the largest, the
// one nearest the middle among those about as large; notes may stand in the empty corners of
// its picture. Given `house` in the slide, no move and no new size is taken that would leave it
// smaller than its least scale: that, and not a region of its own, is what it asks of the notes.
// Nothing here knows QML; the tests (tests/aperture-grid.js) run it with node.
.pragma library

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

// ------------------------------------------------------------------ The grid in pixels

/// The grid over the rectangle (left, top, width, height): its cells reach from `left` to
/// `left + width` and from `top` to `top + height`, `gap` apart
function geometry(left, top, width, height, columns, rows, gap) {
    return { left: left, top: top, width: width, height: height, columns: columns, rows: rows, gap: Math.round(gap),
        pitchX: (width + gap) / columns, pitchY: (height + gap) / rows }
}

/// The line on which column c begins, and the one on which row r begins, in whole pixels
function lineX(g, c) { return Math.round(g.left + c * g.pitchX) }
function lineY(g, r) { return Math.round(g.top + r * g.pitchY) }

/// The rectangle in pixels of w × h cells from cell (x, y)
function rect(g, x, y, w, h) {
    return { x: lineX(g, x), y: lineY(g, y), width: lineX(g, x + w) - lineX(g, x) - g.gap, height: lineY(g, y + h) - lineY(g, y) - g.gap }
}

/// The cell nearest to a point, whole or as a fraction (`exact`)
function column(g, px, exact) { const c = (px - g.left) / g.pitchX; return exact ? c : Math.round(c) }
function row(g, py, exact) { const r = (py - g.top) / g.pitchY; return exact ? r : Math.round(r) }

/// How many whole rows a thing of this height takes: never less than one (a pixel or two over
/// a row, which the rounding of the lines makes, is not another row)
function rowsFor(g, height) { return Math.max(1, Math.ceil((height + g.gap - 2) / g.pitchY)) }

/// Whether a rectangle of pixels lies on the grid: its corner on a cross, its size in whole cells
function onGrid(g, r, tolerance) {
    const t = tolerance === undefined ? 1 : tolerance
    const c = column(g, r.x), w = Math.round((r.width + g.gap) / g.pitchX)
    const y = row(g, r.y), h = Math.round((r.height + g.gap) / g.pitchY)
    const s = rect(g, c, y, w, h)
    return w >= 1 && h >= 1 && Math.abs(s.x - r.x) <= t && Math.abs(s.y - r.y) <= t
        && Math.abs(s.width - r.width) <= t && Math.abs(s.height - r.height) <= t
}

/// The cells a convex shape covers (a list of points in pixels, such as the outline of the
/// building), as blocks of one cell; `margin` pixels of a cell may be touched without counting
function cellsUnder(g, points, margin) {
    const m = margin || 0
    const out = []
    if (!points || points.length < 3) return out
    for (let y = 0; y < g.rows; y++)
        for (let x = 0; x < g.columns; x++) {
            const r = rect(g, x, y, 1, 1)
            const box = [{ x: r.x + m, y: r.y + m }, { x: r.x + r.width - m, y: r.y + m },
                { x: r.x + r.width - m, y: r.y + r.height - m }, { x: r.x + m, y: r.y + r.height - m }]
            if (r.width > 2 * m && r.height > 2 * m && convexMeet(box, points)) out.push({ id: "\u0000cell", x: x, y: y, w: 1, h: 1 })
        }
    return out
}

/// The cells a convex outline lies on, as bits of a mask (cell n = row × columns + column): a
/// cell counts with `clear` pixels of air around it, so what lies on none of them keeps at least
/// that far from everything on those it does not lie on. Row by row: where the outline crosses a
/// row's band it reaches from its leftmost to its rightmost point there.
function covered(g, poly, clear) {
    const c = clear || 0
    const out = new Array(Math.ceil(g.columns * g.rows / 32)).fill(0)
    for (let r = 0; r < g.rows; r++) {
        const y0 = lineY(g, r) - c, y1 = lineY(g, r + 1) - g.gap + c
        let lo = Infinity, hi = -Infinity
        for (let i = 0; i < poly.length; i++) {
            const p = poly[i], q = poly[(i + 1) % poly.length]
            if (p.y >= y0 && p.y <= y1) { lo = Math.min(lo, p.x); hi = Math.max(hi, p.x) }
            for (const y of [y0, y1])
                if ((p.y - y) * (q.y - y) < 0) {
                    const x = p.x + (q.x - p.x) * (y - p.y) / (q.y - p.y)
                    lo = Math.min(lo, x); hi = Math.max(hi, x)
                }
        }
        if (lo >= hi) continue
        for (let col = 0; col < g.columns; col++) {
            const x0 = lineX(g, col) - c, x1 = lineX(g, col + 1) - g.gap + c
            if (x0 < hi && lo < x1) { const n = r * g.columns + col; out[n >> 5] |= 1 << (n & 31) }
        }
    }
    return out
}

/// The cells of rectangles in cells ({ x, y, w, h }), as a mask as `covered` makes it
function maskOf(g, list) {
    const out = new Array(Math.ceil(g.columns * g.rows / 32)).fill(0)
    for (const t of list)
        for (let y = Math.max(0, t.y); y < Math.min(g.rows, t.y + t.h); y++)
            for (let x = Math.max(0, t.x); x < Math.min(g.columns, t.x + t.w); x++) { const n = y * g.columns + x; out[n >> 5] |= 1 << (n & 31) }
    return out
}

function clash(a, b) {
    for (let i = 0; i < a.length; i++) if ((a[i] & b[i]) !== 0) return true
    return false
}

/// Whether two convex outlines meet (the axes of their edges separate them, or nothing does)
function convexMeet(a, b) {
    for (const shape of [a, b])
        for (let i = 0; i < shape.length; i++) {
            const p = shape[i], q = shape[(i + 1) % shape.length]
            const nx = q.y - p.y, ny = p.x - q.x
            let aMin = Infinity, aMax = -Infinity, bMin = Infinity, bMax = -Infinity
            for (const v of a) { const d = v.x * nx + v.y * ny; aMin = Math.min(aMin, d); aMax = Math.max(aMax, d) }
            for (const v of b) { const d = v.x * nx + v.y * ny; bMin = Math.min(bMin, d); bMax = Math.max(bMax, d) }
            if (aMax <= bMin || bMax <= aMin) return false
        }
    return true
}

/// The convex hull of points (Andrew's monotone chain), in order around it
function hull(points) {
    const p = points.slice().sort((a, b) => a.x - b.x || a.y - b.y)
    if (p.length < 3) return p
    const cross = (o, a, b) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    const lower = [], upper = []
    for (const v of p) { while (lower.length >= 2 && cross(lower[lower.length - 2], lower[lower.length - 1], v) <= 0) lower.pop(); lower.push(v) }
    for (let i = p.length - 1; i >= 0; i--) { const v = p[i]; while (upper.length >= 2 && cross(upper[upper.length - 2], upper[upper.length - 1], v) <= 0) upper.pop(); upper.push(v) }
    return lower.slice(0, -1).concat(upper.slice(0, -1))
}

/// A column of cards in whole rows, the oldest first: each card takes the rows its height needs
/// (`heights` in pixels, `folded` the height of a card that shows only its head). Where `room`
/// rows do not hold them all, the oldest fold to their head, and if that is not enough either
/// the oldest step back altogether. Says for each { at (the row from the top of the column),
/// rows, folded, shown }.
function stack(g, heights, folded, room) {
    const want = heights.map(h => rowsFor(g, h))
    const small = rowsFor(g, folded)
    const fold = heights.map(() => false)
    const shown = heights.map(() => true)
    const sum = () => want.reduce((n, r, i) => n + (shown[i] ? (fold[i] ? Math.min(small, r) : r) : 0), 0)
    for (let i = 0; i < heights.length - 1 && sum() > room; i++) fold[i] = true
    for (let i = 0; i < heights.length && sum() > room; i++) shown[i] = false
    let at = 0
    return heights.map((h, i) => {
        const rows = fold[i] ? Math.min(small, want[i]) : want[i]
        const out = { at: at, rows: rows, folded: fold[i] && small < want[i], shown: shown[i] }
        if (shown[i]) at += rows
        return out
    })
}

// ------------------------------------------------------------------ The building

/// The rooms of the building (ApScene) in `rows` rows, in sides of a box, and how far its picture
/// reaches at a scale of one from its origin (the corner of the floor at u = v = 0). `parts` are
/// its rooms in order ({ net, list, chamber }), `m` its measures ({ gap, pad, deep, wallH,
/// baseH, street, belt, chamberW }), `fall` how a unit along u, v and up falls on the picture.
/// The next row begins when this one has its share of the length; every other row stands back
/// a little. `outline` is the base, the floor and the walls as they fall on the picture, a
/// little wider than the plan: the picture draws its base and the hatch at the end of the belt
/// a little beyond it.
function rooms(parts, m, rows, fall) {
    const wide = p => p.chamber ? m.chamberW : p.list.length * (1 + m.gap) - m.gap + 2 * m.pad
    const all = parts.reduce((n, p) => n + wide(p), 0)
    const out = []
    let u = 0, row = 0, done = 0
    for (const p of parts) {
        const w = wide(p)
        if (row < rows - 1 && done > 0 && done + w / 2 > all * (row + 1) / rows) { row += 1; u = row % 2 ? 1.2 : 0 }
        out.push({ net: p.net, list: p.list, u: u, v: row * (m.deep + m.street), w: w, row: row, chamber: !!p.chamber })
        u += w
        done += w
    }
    const maxU = Math.max(...out.map(r => r.u + r.w)) + 0.6
    const maxV = Math.max(...out.map(r => r.v + m.deep)) + 0.6 + m.belt
    const points = []
    for (const u of [-0.2, maxU + 0.8])
        for (const v of [-0.2, maxV])
            for (const z of [-m.baseH, m.wallH]) points.push({ x: (u - v) * fall.ux, y: (u + v) * fall.uy - z * fall.zy })
    return { rooms: out, rows: row + 1, maxU: maxU, maxV: maxV,
        left: -maxV * fall.ux, right: maxU * fall.ux, top: -(m.wallH + 0.6) * fall.zy, bottom: (maxU + maxV) * fall.uy + m.baseH * fall.zy,
        outline: hull(points) }
}

/// The scale and the origin with which a building (rooms) fills the rectangle r, in its middle;
/// `part` (at most 1) of that scale draws it smaller in the middle of r
function fit(b, r, part) {
    const k = Math.max(0.001, Math.min(r.width / (b.right - b.left + 1), r.height / (b.bottom - b.top + 0.4)) * (part || 1))
    return { k: k, ox: r.x + (r.width - (b.right - b.left) * k) / 2 - b.left * k, oy: r.y + (r.height - (b.bottom - b.top) * k) / 2 - b.top * k }
}

/// The outline of a building fitted into r, in pixels
function outline(b, r, part) {
    const f = fit(b, r, part)
    return b.outline.map(p => ({ x: f.ox + p.x * f.k, y: f.oy + p.y * f.k }))
}

/// How much smaller than its block a building may be drawn, in the middle of it: so a smaller
/// building can stand where the notes leave its middle free and take its corners
const parts = [1, 0.94, 0.88, 0.83, 0.78, 0.73, 0.69, 0.65]

// Every way to draw a building on the cells of a grid, once for a grid and its buildings
let ways = null
/// Every way to draw one of the buildings (one per number of rows, `buildings`): on every block
/// of at least 3 × 2 cells, fitted into it at each of `parts` of its full scale. Each { x, y, w,
/// h, b (which), part, k, score, d (how far its middle is from the middle of the grid, in
/// cells) }, the best first: a building with more rows counts only where it is clearly larger
/// (4 % a row), as ApScene chose its rows before.
///
/// There are tens of thousands of them and the first few hundred answer nearly every question,
/// so only the blocks are sorted; `spot(ways, n)` finds the nth when it is asked for: smaller
/// parts have the blocks in the same order, so the next is the best of the heads of `parts` lists.
function spots(g, buildings) {
    // Asked again with the same things: the key need not even be written
    if (ways && ways.grid === g && ways.buildings === buildings) return ways
    const key = JSON.stringify([g.left, g.top, g.width, g.height, g.columns, g.rows, g.gap,
        buildings.map(b => [b.rows, b.left, b.right, b.top, b.bottom, b.outline])])
    if (ways && ways.key === key) { ways.grid = g; ways.buildings = buildings; return ways }
    const blocks = []
    // How much a building counts, once for each and not for every place
    const worth = buildings.map(b => 1 / Math.pow(1.04, Math.max(0, b.rows - 2)))
    for (let h = 2; h <= g.rows; h++)
        for (let w = 3; w <= g.columns; w++)
            for (let y = 0; y + h <= g.rows; y++)
                for (let x = 0; x + w <= g.columns; x++) {
                    const r = rect(g, x, y, w, h)
                    const d = Math.hypot(x + w / 2 - g.columns / 2, (y + h / 2 - g.rows / 2) * g.pitchY / g.pitchX)
                    for (let i = 0; i < buildings.length; i++) {
                        const k = fit(buildings[i], r).k
                        blocks.push({ x: x, y: y, w: w, h: h, b: i, k: k, score: k * worth[i], d: d })
                    }
                }
    blocks.sort((a, b) => b.score - a.score || a.d - b.d || a.w * a.h - b.w * b.h)
    ways = { key: key, grid: g, buildings: buildings, blocks: blocks, heads: parts.map(() => 0), found: [], length: blocks.length * parts.length }
    return ways
}
/// The nth best of the ways to draw a building
function spot(from, n) {
    while (from.found.length <= n) {
        let at = -1, top = -1
        for (let i = 0; i < parts.length; i++) {
            if (from.heads[i] >= from.blocks.length) continue
            const score = from.blocks[from.heads[i]].score * parts[i]
            if (score > top) { top = score; at = i }
        }
        if (at < 0) return null
        const o = from.blocks[from.heads[at]]
        from.heads[at] += 1
        from.found.push({ x: o.x, y: o.y, w: o.w, h: o.h, b: o.b, part: parts[at], k: o.k * parts[at], score: top, d: o.d, mask: null, clear: 0 })
    }
    return from.found[n]
}

/// Where the building stands among the tiles of `layout` and the cells `keep` ({ x, y, w, h }):
/// on no cell of theirs, with `clear` pixels of air (a quarter of a gutter), as large as it can be; of
/// the ways that are at most 4 % smaller, the one nearest the middle. { x, y, w, h, b, k } in
/// cells, or null where it has no room at all (or there is no building).
function house(g, layout, buildings, opts) {
    const o = opts || {}
    if (!buildings || buildings.length === 0) return null
    const list = spots(g, buildings)
    const taken = maskOf(g, layout.concat(o.keep || []))
    const clear = o.clear !== undefined ? o.clear : g.gap / 4
    const least = o.least || 0
    // No way further down the list is as large as the least: k is at most score × this
    const boost = Math.max(...buildings.map(b => Math.pow(1.04, Math.max(0, b.rows - 2))))
    let best = null, pick = null
    for (let i = 0; i < list.length; i++) {
        const s = spot(list, i)
        if (best && s.score < best.score * 0.96) break
        if (s.score * boost < least) break
        if (s.k < least) continue
        if (!s.mask || s.clear !== clear) { s.mask = covered(g, outline(buildings[s.b], rect(g, s.x, s.y, s.w, s.h), s.part), clear - 2); s.clear = clear }
        if (clash(s.mask, taken)) continue
        if (!best) best = s
        if (!pick || s.d < pick.d - 1e-9) pick = s
    }
    return pick ? { x: pick.x, y: pick.y, w: pick.w, h: pick.h, b: pick.b, part: pick.part, k: pick.k, rows: buildings[pick.b].rows } : null
}

/// Whether the building keeps its least scale among the tiles of `layout` (always where the
/// slide asks nothing of the kind)
function roomy(layout, slide) {
    const h = slide && slide.house
    if (!h || !h.buildings || h.buildings.length === 0 || !(h.least > 0)) return true
    return house(h.grid, layout, h.buildings, { keep: h.keep, least: h.least, clear: h.clear }) !== null
}

// ------------------------------------------------------------------ The layout of the tiles

function overlaps(a, b) {
    return a.id !== b.id && a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

function copy(layout) { return layout.map(t => Object.assign({}, t)) }

/// Top to bottom, then left to right: the order tiles rise in
function sorted(layout) {
    return layout.slice().sort((a, b) => a.y - b.y || a.x - b.x)
}

/// What the slide itself takes and how many rows it has: { blocked: [{ x, y, w, h }], rows,
/// house }, `house` what the building asks ({ grid, buildings, keep, least, clear }, see
/// roomy). Without it the grid is open below and has nothing of its own.
function slideOf(opts) {
    return { blocked: (opts && opts.blocked) || [], rows: opts && opts.rows > 0 ? opts.rows : 0, house: (opts && opts.house) || null }
}

/// Whether t may stand where it is: inside the slide, on nothing of the slide's own and on none
/// of `others`
function fits(t, others, columns, slide) {
    if (t.x < 0 || t.y < 0 || t.x + t.w > columns) return false
    if (slide.rows > 0 && t.y + t.h > slide.rows) return false
    const probe = Object.assign({}, t, { id: t.id === undefined ? "\u0000probe" : t.id })
    return !slide.blocked.some(b => overlaps(probe, Object.assign({ id: "\u0000block" }, b))) && !others.some(o => overlaps(probe, o))
}

/// The largest size, down to its minimum, with which t fits where it stands; null if none does
function shrunk(t, others, columns, slide) {
    let best = null
    for (let w = t.w; w >= (t.minW || 1); w--)
        for (let h = t.h; h >= (t.minH || 1); h--)
            if ((!best || w * h > best.w * best.h) && fits({ id: t.id, x: t.x, y: t.y, w: w, h: h }, others, columns, slide)) best = { w: w, h: h }
    return best
}

/// The free place for t nearest to where it is, in cells (a cell across counts as much as one
/// down; among equals the one first in reading order); below everything when the slide is full.
/// With `keep`, the nearest where the building keeps its room too, where there is one.
function nearest(t, others, columns, slide, keep) {
    const rows = slide.rows > 0 ? slide.rows : Math.max(rowsOf(others), t.y + t.h) + t.h
    const free = []
    for (let y = 0; y + t.h <= rows; y++)
        for (let x = 0; x + t.w <= columns; x++)
            if (fits({ id: t.id, x: x, y: y, w: t.w, h: t.h }, others, columns, slide)) free.push({ x: x, y: y, d: (x - t.x) * (x - t.x) + (y - t.y) * (y - t.y) })
    free.sort((a, b) => a.d - b.d || a.y - b.y || a.x - b.x)
    if (keep && slide.house)
        for (const p of free)
            if (roomy(others.concat([{ id: t.id, x: p.x, y: p.y, w: t.w, h: t.h }]), slide)) return { x: p.x, y: p.y }
    if (free.length > 0) return { x: free[0].x, y: free[0].y }
    // Nothing on the slide: below what there is, where the sheet scrolls
    let y = Math.max(rowsOf(others), rowsOf(slide.blocked))
    while (!fits({ id: t.id, x: clamp(t.x, 0, columns - t.w), y: y, w: t.w, h: t.h }, others, columns, { blocked: slide.blocked, rows: 0 })) y++
    return { x: clamp(t.x, 0, columns - t.w), y: y }
}

/// The sizes of t from its own down to its minimum, the largest first
function sizes(t) {
    const out = []
    for (let w = t.w; w >= (t.minW || 1); w--)
        for (let h = t.h; h >= (t.minH || 1); h--) out.push({ w: w, h: h })
    return out.sort((a, b) => b.w * b.h - a.w * a.h || b.w - a.w)
}

/// A place on the slide for t where there is none at its size: the nearest free place at a
/// smaller size (down to its minimum), else one that a tile already placed makes by growing
/// smaller where it stands, whole cells at a time, the least lost first. Sets t and the tile
/// that made room and says whether it found one; the slide must have rows.
function squeeze(t, placed, columns, slide) {
    if (!(slide.rows > 0)) return false
    const on = (small, others) => {
        const at = nearest(small, others, columns, slide)
        return at.y + small.h <= slide.rows ? at : null
    }
    for (const size of sizes(t)) {
        const at = on(Object.assign({}, t, size), placed)
        if (at) { Object.assign(t, size, at); return true }
    }
    let best = null
    for (const o of placed) {
        for (const less of sizes(o).slice(1)) {
            const others = placed.map(p => p === o ? Object.assign({}, o, less) : p)
            for (const size of sizes(t)) {
                const at = on(Object.assign({}, t, size), others)
                if (!at) continue
                const kept = less.w * less.h + size.w * size.h
                if (!best || kept > best.kept) best = { kept: kept, o: o, less: less, size: size, at: at }
                break
            }
        }
    }
    if (!best) return false
    best.o.w = best.less.w
    best.o.h = best.less.h
    Object.assign(t, best.size, best.at)
    return true
}

/// Every tile stays where it was put unless it lies on another: then it goes down. `fixed` (an
/// id) never moves. Nothing rises: the notes of the slide stand around its drawing.
function compact(layout, fixed) {
    const out = []
    const pinned = layout.filter(t => t.id === fixed)
    for (const t of pinned) out.push(Object.assign({}, t))
    for (const t of sorted(layout)) {
        if (t.id === fixed) continue
        const n = Object.assign({}, t)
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

/// What `moved` covers makes room: each tile it lies on goes to the place `moved` left (`from`,
/// where it fits there: the two trade places), else to the free place nearest to where it stood,
/// the one nearest to it first; where the slide has no such place at its size, it takes the
/// nearest at a smaller one, down to its minimum. Everything else stays. Given a building that
/// asks for room, a place is free only where the building keeps it.
function makeRoom(layout, moved, columns, slide, from) {
    const out = copy(layout)
    const m = out.find(t => t.id === moved)
    const hit = sorted(out.filter(t => overlaps(t, m)))
    const placed = out.filter(t => t.id === moved || hit.indexOf(t) < 0)
    for (const t of hit) {
        let at = null
        if (from && hit.length === 1) {
            const there = { id: t.id, x: clamp(from.x, 0, columns - t.w), y: from.y, w: t.w, h: t.h }
            if (slide.rows > 0) there.y = clamp(there.y, 0, Math.max(0, slide.rows - t.h))
            if (fits(there, placed, columns, slide) && roomy(placed.concat([there]), slide)) at = { x: there.x, y: there.y }
        }
        if (!at) at = nearest(t, placed, columns, slide, true)
        if (slide.rows > 0 && at.y + t.h > slide.rows) {
            // Smaller, largest first
            const sizes = []
            for (let w = t.w; w >= (t.minW || 1); w--)
                for (let h = t.h; h >= (t.minH || 1); h--) if (w * h < t.w * t.h) sizes.push({ w: w, h: h })
            sizes.sort((a, b) => b.w * b.h - a.w * a.h)
            for (const size of sizes) {
                const small = Object.assign({}, t, size)
                const there = nearest(small, placed, columns, slide, true)
                if (there.y + size.h <= slide.rows) { t.w = size.w; t.h = size.h; at = there; break }
            }
        }
        t.x = at.x
        t.y = at.y
        placed.push(t)
    }
    return out
}

/// The tile with id to (x, y), kept inside the columns (and on the slide, given `opts`)
function move(layout, id, x, y, columns, opts) {
    const out = copy(layout)
    const t = out.find(t => t.id === id)
    if (!t) return out
    const from = { x: t.x, y: t.y }
    t.x = clamp(Math.round(x), 0, columns - t.w)
    t.y = Math.max(0, Math.round(y))
    if (!opts) return compact(pushDown(out, id), id)
    const slide = slideOf(opts)
    if (slide.rows > 0) t.y = clamp(t.y, 0, Math.max(0, slide.rows - t.h))
    // Where it is let go if that is free of the slide's own things, else the nearest place that
    // is, free of other tiles first; and only where everything it covers finds room on the slide
    return placed(out, t, positions(t, out, columns, slide), columns, slide, from) || copy(layout)
}

/// The places for t free of the slide's own things, the nearest to where it is first, and among
/// equally near ones those where it covers no other tile
function positions(t, layout, columns, slide) {
    const others = layout.filter(o => o.id !== t.id)
    const height = slide.rows > 0 ? slide.rows : Math.max(rowsOf(layout), t.y + t.h) + t.h
    const out = []
    for (let y = 0; y + t.h <= height; y++)
        for (let x = 0; x + t.w <= columns; x++) {
            const p = { id: t.id, x: x, y: y, w: t.w, h: t.h }
            if (!fits(p, [], columns, slide)) continue
            out.push({ x: x, y: y, d: (x - t.x) * (x - t.x) + (y - t.y) * (y - t.y), hits: others.some(o => overlaps(p, o)) ? 1 : 0 })
        }
    // Where it was let go counts first: a free place beside it only when it is not further
    return out.sort((a, b) => a.d - b.d || a.hits - b.hits || a.y - b.y || a.x - b.x)
}

/// The layout with t at the first of these places where everything it covers finds room on
/// the slide and the building keeps its room; null where none does
function placed(layout, t, places, columns, slide, from) {
    for (const p of places.slice(0, 24)) {
        const next = copy(layout)
        const m = next.find(o => o.id === t.id)
        m.x = p.x; m.y = p.y; m.w = t.w; m.h = t.h
        const out = makeRoom(next, t.id, columns, slide, from)
        if ((slide.rows <= 0 || out.every(o => o.y + o.h <= slide.rows)) && roomy(out, slide)) return out
    }
    return null
}

/// The tile with id to w × h cells, inside its limits and the columns (and the slide)
function resize(layout, id, w, h, columns, opts) {
    const out = copy(layout)
    const t = out.find(t => t.id === id)
    if (!t) return out
    const minW = t.minW || 1, minH = t.minH || 1
    const maxW = Math.min(t.maxW || columns, columns - t.x)
    let maxH = t.maxH || 12
    t.w = clamp(Math.round(w), minW, maxW)
    t.h = clamp(Math.round(h), minH, maxH)
    if (!opts) return compact(pushDown(out, id), id)
    const slide = slideOf(opts)
    if (slide.rows > 0) t.h = clamp(t.h, minH, Math.max(minH, slide.rows - t.y))
    // It grows only as far as the slide lets it: the largest size up to the one asked for that
    // covers none of the slide's own cells and leaves room for what it covers
    const want = { w: t.w, h: t.h }
    const sizes = []
    for (let ww = want.w; ww >= minW; ww--)
        for (let hh = want.h; hh >= minH; hh--)
            if (fits({ id: t.id, x: t.x, y: t.y, w: ww, h: hh }, [], columns, slide)) sizes.push({ w: ww, h: hh })
    sizes.sort((a, b) => b.w * b.h - a.w * a.h || (Math.abs(a.w - want.w) + Math.abs(a.h - want.h)) - (Math.abs(b.w - want.w) + Math.abs(b.h - want.h)))
    for (const size of sizes) {
        const done = placed(out, Object.assign({}, t, size), [{ x: t.x, y: t.y }], columns, slide)
        if (done) return done
    }
    return copy(layout)
}

/// The first place where a tile of w × h fits, from the top left
function free(layout, w, h, columns, opts) {
    const slide = slideOf(opts)
    const height = slide.rows > 0 ? slide.rows : 200
    for (let y = 0; y + h <= height; y++)
        for (let x = 0; x + w <= columns; x++)
            if (fits({ x: x, y: y, w: w, h: h }, layout, columns, slide)) return { x: x, y: y }
    return opts ? nearest({ id: "\u0000probe", x: 0, y: 0, w: w, h: h }, layout, columns, slide) : { x: 0, y: rowsOf(layout) }
}

/// Where a new tile goes ({ w, h, minW, minH }): the first place where it fits at its size and
/// the building keeps its room, else the first where it fits smaller, down to its minimum; else
/// below everything. { x, y, w, h }
function room(layout, t, columns, opts) {
    const slide = slideOf(opts)
    const height = slide.rows > 0 ? slide.rows : 200
    for (let w = t.w; w >= (t.minW || t.w); w--)
        for (let h = t.h; h >= (t.minH || t.h); h--)
            for (let y = 0; y + h <= height; y++)
                for (let x = 0; x + w <= columns; x++)
                    if (fits({ x: x, y: y, w: w, h: h }, layout, columns, slide) && roomy(layout.concat([{ id: "\u0000probe", x: x, y: y, w: w, h: h }]), slide)) return { x: x, y: y, w: w, h: h }
    // A row high, as wide as it can be, before it goes below the slide
    for (let w = t.w; w >= Math.min(2, t.w); w--)
        for (let y = 0; y < height; y++)
            for (let x = 0; x + w <= columns; x++)
                if (fits({ x: x, y: y, w: w, h: 1 }, layout, columns, slide) && roomy(layout.concat([{ id: "\u0000probe", x: x, y: y, w: w, h: 1 }]), slide)) return { x: x, y: y, w: w, h: 1 }
    const at = free(layout, t.w, t.h, columns, opts)
    return { x: at.x, y: at.y, w: t.w, h: t.h }
}

/// How many rows the layout takes
function rows(layout) { return rowsOf(layout) }
function rowsOf(layout) {
    return layout.reduce((m, t) => Math.max(m, t.y + t.h), 0)
}

/// A layout that is sound: inside the columns, without overlaps, and (given `opts`) on the
/// slide and off its own things. Without `opts` it also rises as far as it goes.
function settle(layout, columns, opts) {
    let out = copy(layout).map(t => {
        t.w = clamp(t.w, t.minW || 1, Math.min(t.maxW || columns, columns))
        t.h = clamp(t.h, t.minH || 1, t.maxH || 12)
        t.x = clamp(t.x, 0, columns - t.w)
        t.y = Math.max(0, t.y)
        return t
    })
    if (opts) {
        const slide = slideOf(opts)
        // Every tile that is free where it stands keeps its place; the others, in reading order,
        // first grow smaller where they stand (down to their minimum), and only where that is
        // not enough go to the nearest free place: a note steps back from what grew into its
        // cells, it does not take another's
        const placed = []
        const rest = []
        for (const t of sorted(out)) {
            if (fits(t, placed, columns, slide)) placed.push(t)
            else rest.push(t)
        }
        for (const t of rest) {
            const smaller = shrunk(t, placed, columns, slide)
            if (smaller) { t.w = smaller.w; t.h = smaller.h }
            else if (!squeeze(t, placed, columns, slide)) { const at = nearest(t, placed, columns, slide); t.x = at.x; t.y = at.y }
            placed.push(t)
        }
        return out.map(t => placed.find(p => p.id === t.id))
    }
    // Overlaps resolve in reading order: the later one goes below
    const placed = []
    for (const t of sorted(out)) {
        while (placed.some(p => overlaps(t, p))) t.y++
        placed.push(t)
    }
    out = out.map(t => placed.find(p => p.id === t.id))
    return compact(out, null)
}

/// Whether two things take the same cells
function sameCells(a, b) { return a.x === b.x && a.y === b.y && a.w === b.w && a.h === b.h }
/// Whether two layouts put every tile at the same place and size
function same(a, b) {
    if (!a || !b || a.length !== b.length) return false
    return a.every(t => { const o = b.find(p => p.id === t.id); return !!o && sameCells(o, t) })
}

// ------------------------------------------------------------------ Notes at a point

/// Whether a rectangle {x, y, width, height} meets another, kept apart by a margin
function meets(a, b, margin) {
    const m = margin || 0
    return a.x < b.x + b.width + m && b.x < a.x + a.width + m && a.y < b.y + b.height + m && b.y < a.y + a.height + m
}

/// How long the leader from a point to a rectangle is, drawn as it is on the slide: up or down,
/// then across. Below the point counts a little more: the note stands over what it names.
function reach(p, r) {
    const dx = Math.max(r.x - p.x, 0, p.x - (r.x + r.width))
    const dy = Math.max(r.y - p.y, 0, p.y - (r.y + r.height))
    return dx + dy * (r.y + r.height / 2 > p.y ? 1.4 : 1)
}

/// Where a note of w x h that names the point p stands: free of every taken rectangle (with a
/// margin), inside the bounds, and as near to p as it can. On the grid where that is near
/// enough: its upper left corner on a cross, or its right edge at the end of a column, its top
/// on a row line or its foot at the end of a row. Else the nearest free place off the grid, and
/// where there is none at all, the place above and right of p (as the note stood before).
/// Returns { x, y, width, height, on } with on whether it stands on the grid.
function label(g, p, w, h, taken, bounds, opts) {
    const o = opts || {}
    const margin = o.margin !== undefined ? o.margin : Math.round(g.gap / 2)
    const far = o.far !== undefined ? o.far : 2.6 * g.pitchY
    const step = o.step || Math.max(4, Math.round(g.gap / 3))
    const rise = o.rise || 0
    const free = r => r.x >= bounds.x && r.y >= bounds.y && r.x + r.width <= bounds.x + bounds.width
        && r.y + r.height <= bounds.y + bounds.height && !taken.some(t => meets(r, t, margin))
    const best = (list) => {
        let out = null, d = Infinity
        for (const r of list) {
            if (!free(r)) continue
            const here = reach(p, r)
            if (here < d) { d = here; out = r }
        }
        return out ? { r: out, d: d } : null
    }
    const xs = [], ys = []
    for (let c = 0; c < g.columns; c++) xs.push(lineX(g, c))
    for (let c = 1; c <= g.columns; c++) xs.push(lineX(g, c) - g.gap - w)
    for (let r = 0; r < g.rows; r++) ys.push(lineY(g, r))
    for (let r = 1; r <= g.rows; r++) ys.push(lineY(g, r) - g.gap - h)
    const on = []
    for (const x of xs) for (const y of ys) on.push({ x: x, y: y, width: w, height: h })
    const grid = best(on)
    if (grid && grid.d <= far) return Object.assign({ on: true }, grid.r)
    // Off the grid: beside the point, left or right of its leader, at every height in steps
    const off = []
    for (let d = rise; d <= far * 2; d += step)
        for (const x of [p.x + step * 3, p.x - step * 3 - w, p.x - w / 2])
            off.push({ x: Math.round(x), y: Math.round(p.y - d - h), width: w, height: h }, { x: Math.round(x), y: Math.round(p.y + d), width: w, height: h })
    const loose = best(off)
    if (loose && (!grid || loose.d < grid.d)) return Object.assign({ on: false }, loose.r)
    if (grid) return Object.assign({ on: true }, grid.r)
    return { x: Math.round(p.x + step * 3), y: Math.round(p.y - rise - h), width: w, height: h, on: false }
}

/// The leader from a point to a note, as at most two straight pieces: up or down from the point
/// to the height of the note, then across to its near edge. Returns the corner and the end.
function leader(p, r) {
    if (p.x >= r.x && p.x <= r.x + r.width) {
        const y = p.y < r.y ? r.y : p.y > r.y + r.height ? r.y + r.height : p.y
        return { corner: { x: p.x, y: y }, end: { x: p.x, y: y } }
    }
    const y = p.y >= r.y && p.y <= r.y + r.height ? p.y : r.y + Math.min(r.height / 2, 22)
    const x = p.x < r.x ? r.x : r.x + r.width
    return { corner: { x: p.x, y: y }, end: { x: x, y: y } }
}

if (typeof module !== "undefined") module.exports = {
    meets, reach, label, leader, sizes, squeeze, covered, maskOf, rooms, fit, outline, spots, spot, house, roomy,
    geometry, lineX, lineY, rect, column, row, rowsFor, onGrid, cellsUnder, convexMeet, hull, stack, shrunk, room, positions, placed,
    overlaps, compact, pushDown, makeRoom, fits, nearest, move, resize, free, rows, settle, same, sameCells
}
