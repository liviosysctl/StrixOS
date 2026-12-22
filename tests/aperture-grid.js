// The tests of shell/qml/ApGrid.js, the grid of Aperture's slide and the layout of its notes.
// They run with node alone: `node tests/aperture-grid.js` (from the root of the repository, or
// with the path of ApGrid.js as the first argument). The file is QML's: its `.pragma library`
// line is left out, the rest is plain JavaScript.
"use strict"
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const file = process.argv[2] || path.join(__dirname, "..", "shell", "qml", "ApGrid.js")
const source = fs.readFileSync(file, "utf8").replace(/^\.pragma library$/m, "")
const module_ = { exports: {} }
new Function("module", source)(module_)
const G = module_.exports

let failed = 0, passed = 0
function test(name, body) {
    try { body(); passed++ } catch (e) { failed++; console.log("FAIL " + name + "\n  " + (e && e.message)) }
}
const at = (layout, id) => layout.find(t => t.id === id)
const sound = (layout, columns, slide) => {
    for (const a of layout) {
        assert.ok(a.x >= 0 && a.y >= 0 && a.x + a.w <= columns, a.id + " leaves the columns")
        if (slide && slide.rows) assert.ok(a.y + a.h <= slide.rows, a.id + " leaves the rows")
        for (const b of layout) assert.ok(!G.overlaps(a, b), a.id + " lies on " + b.id)
        for (const b of (slide && slide.blocked) || []) assert.ok(!G.overlaps(a, Object.assign({ id: "block" }, b)), a.id + " lies on the slide's own cells")
    }
}

// ------------------------------------------------------------------ The grid in pixels

const g = G.geometry(40, 40, 1840, 970, 12, 8, 24)

test("the cells reach exactly from the first line to the far edges", () => {
    const all = G.rect(g, 0, 0, 12, 8)
    assert.deepStrictEqual(all, { x: 40, y: 40, width: 1840, height: 970 })
})

test("every line lies on a whole pixel and two neighbours are one gutter apart", () => {
    for (let c = 0; c < 12; c++) {
        const a = G.rect(g, c, 0, 1, 1)
        assert.strictEqual(a.x, Math.round(a.x))
        if (c < 11) assert.strictEqual(G.rect(g, c + 1, 0, 1, 1).x - (a.x + a.width), 24)
    }
    for (let r = 0; r < 7; r++) assert.strictEqual(G.rect(g, 0, r + 1, 1, 1).y - (G.rect(g, 0, r, 1, 1).y + G.rect(g, 0, r, 1, 1).height), 24)
})

test("a rectangle of several cells ends where its last cell ends", () => {
    const a = G.rect(g, 3, 2, 4, 3), last = G.rect(g, 6, 4, 1, 1)
    assert.strictEqual(a.x + a.width, last.x + last.width)
    assert.strictEqual(a.y + a.height, last.y + last.height)
})

test("a point goes to the nearest line", () => {
    assert.strictEqual(G.column(g, 40), 0)
    assert.strictEqual(G.column(g, 40 + 155.33 * 3 + 60), 3)
    assert.strictEqual(G.column(g, 40 + 155.33 * 3 + 90), 4)
    assert.strictEqual(G.row(g, 40 + 124.25 * 5), 5)
})

test("a height takes the whole rows it needs, at least one", () => {
    assert.strictEqual(G.rowsFor(g, 10), 1)
    assert.strictEqual(G.rowsFor(g, G.rect(g, 0, 0, 1, 1).height), 1)
    assert.strictEqual(G.rowsFor(g, G.rect(g, 0, 0, 1, 1).height + 1), 1)
    assert.strictEqual(G.rowsFor(g, G.rect(g, 0, 0, 1, 1).height + 4), 2)
    assert.strictEqual(G.rowsFor(g, G.rect(g, 0, 0, 1, 2).height), 2)
})

test("what stands on the grid is on it, what is near it is not", () => {
    assert.ok(G.onGrid(g, G.rect(g, 2, 1, 7, 6)))
    const r = G.rect(g, 9, 2, 3, 3)
    assert.ok(!G.onGrid(g, Object.assign({}, r, { x: r.x + 6 })))
    assert.ok(!G.onGrid(g, Object.assign({}, r, { height: r.height - 10 })))
})

test("the grid holds at every size: lines whole, gutters equal, far edges exact", () => {
    for (const [w, h] of [[1920, 1080], [2560, 1440], [3440, 1440], [1920, 1200], [1366, 768], [1280, 1024]]) {
        const u = h / 1080, edge = Math.round(40 * u), foot = Math.round(70 * u)
        const s = G.geometry(edge, edge, w - 2 * edge, h - edge - foot, 12, 8, Math.round(24 * u))
        const all = G.rect(s, 0, 0, 12, 8)
        assert.strictEqual(all.x + all.width, w - edge, w + "x" + h)
        assert.strictEqual(all.y + all.height, h - foot, w + "x" + h)
        for (let c = 0; c < 11; c++) assert.strictEqual(G.rect(s, c + 1, 0, 1, 1).x - (G.rect(s, c, 0, 1, 1).x + G.rect(s, c, 0, 1, 1).width), s.gap)
    }
})

test("the cells under a shape are the ones it covers", () => {
    // A diamond in the middle of the cells (4..7, 2..5)
    const a = G.rect(g, 4, 2, 4, 4)
    const cx = a.x + a.width / 2, cy = a.y + a.height / 2
    const diamond = [{ x: cx, y: a.y + 10 }, { x: a.x + a.width - 10, y: cy }, { x: cx, y: a.y + a.height - 10 }, { x: a.x + 10, y: cy }]
    const under = G.cellsUnder(g, diamond, 0).map(c => c.x + "," + c.y)
    for (const c of ["5,2", "6,2", "4,3", "7,3", "4,4", "7,4", "5,5", "6,5"]) assert.ok(under.indexOf(c) >= 0, c + " is covered")
    for (const c of ["4,2", "7,2", "4,5", "7,5", "3,3", "8,4"]) assert.ok(under.indexOf(c) < 0, c + " is not")
})

test("the hull of points goes around them", () => {
    const h = G.hull([{ x: 0, y: 0 }, { x: 4, y: 0 }, { x: 2, y: 1 }, { x: 4, y: 4 }, { x: 0, y: 4 }])
    assert.strictEqual(h.length, 4)
})

test("cards stack in whole rows, the oldest fold first, then step back", () => {
    const row = G.rect(g, 0, 0, 1, 1).height, two = G.rect(g, 0, 0, 1, 2).height
    // Two cards of two rows each fill four rows
    let s = G.stack(g, [two - 5, two - 5], 60, 4)
    assert.deepStrictEqual(s.map(c => [c.at, c.rows, c.folded, c.shown]), [[0, 2, false, true], [2, 2, false, true]])
    // A third: the two older fold to their head, the newest stays open
    s = G.stack(g, [two - 5, two - 5, two - 5], 60, 4)
    assert.deepStrictEqual(s.map(c => [c.at, c.rows, c.folded, c.shown]), [[0, 1, true, true], [1, 1, true, true], [2, 2, false, true]])
    // Short of room even so: the oldest step back
    s = G.stack(g, [two - 5, two - 5, two - 5], 60, 3)
    assert.deepStrictEqual(s.map(c => [c.rows, c.shown]), [[1, false], [1, true], [2, true]])
    // A card of one row does not fold
    s = G.stack(g, [row - 5, two - 5], 60, 4)
    assert.deepStrictEqual(s.map(c => [c.at, c.rows, c.folded]), [[0, 1, false], [1, 2, false]])
})

// ------------------------------------------------------------------ The layout, as it was

const two = [{ id: "a", x: 0, y: 0, w: 2, h: 2 }, { id: "b", x: 2, y: 0, w: 2, h: 2 }]

test("without the slide, a moved tile pushes what it covers down", () => {
    const out = G.move(two, "a", 2, 0, 12)
    assert.deepStrictEqual([at(out, "a").x, at(out, "a").y, at(out, "b").y], [2, 0, 2])
    sound(out, 12)
})

test("without the slide, a resized tile keeps its limits", () => {
    const out = G.resize([{ id: "a", x: 0, y: 0, w: 2, h: 2, minW: 2, maxW: 4 }], "a", 9, 1, 12)
    assert.deepStrictEqual([at(out, "a").w, at(out, "a").h], [4, 1])
})

test("without the slide, settling resolves overlaps in reading order, the later one below", () => {
    const out = G.settle([{ id: "a", x: 0, y: 3, w: 2, h: 2 }, { id: "b", x: 0, y: 3, w: 2, h: 2 }], 12)
    sound(out, 12)
    assert.deepStrictEqual([at(out, "a").y, at(out, "b").y], [3, 5])
})

test("free finds the first place from the top left", () => {
    assert.deepStrictEqual(G.free(two, 2, 2, 12), { x: 4, y: 0 })
    assert.deepStrictEqual(G.free(two, 12, 1, 12), { x: 0, y: 2 })
})

// ------------------------------------------------------------------ The layout on the slide

// A slide with cells of its own: where GLaDOS hangs at the upper left, the core at the upper
// right, the title at the lower right, and a diagonal band through the middle (the building
// took those before it learnt to take what the notes leave; the rules hold for any such cells)
const building = [[3, 1], [4, 1], [2, 2], [3, 2], [4, 2], [5, 2], [2, 3], [3, 3], [4, 3], [5, 3], [6, 3], [7, 3],
    [3, 4], [4, 4], [5, 4], [6, 4], [7, 4], [8, 4], [4, 5], [5, 5], [6, 5], [7, 5], [8, 5], [6, 6], [7, 6]].map(([x, y]) => ({ x: x, y: y, w: 1, h: 1 }))
const fixed = [{ x: 0, y: 0, w: 3, h: 4 }, { x: 9, y: 0, w: 3, h: 2 }, { x: 9, y: 6, w: 3, h: 2 }]
const slide = { blocked: fixed.concat(building), rows: 8 }
const first = [
    { id: "todos", x: 0, y: 4, w: 3, h: 4, minW: 2, minH: 2, maxW: 6, maxH: 8 },
    { id: "today", x: 9, y: 2, w: 3, h: 3, minW: 2, minH: 2, maxW: 6, maxH: 8 },
    { id: "system", x: 6, y: 0, w: 3, h: 3, minW: 2, minH: 2, maxW: 6, maxH: 4 },
    { id: "facility", x: 3, y: 0, w: 3, h: 1, minW: 2, minH: 1, maxW: 12, maxH: 8 },
    { id: "staff", x: 3, y: 6, w: 3, h: 2, minW: 2, minH: 2, maxW: 12, maxH: 6 }
]

test("the first layout is sound on the slide and stays as it is", () => {
    sound(first, 12, slide)
    assert.ok(G.same(G.settle(first, 12, slide), first))
})

test("a tile dragged onto the building lands beside it, never on it", () => {
    const out = G.move(first, "staff", 4, 3, 12, slide)
    sound(out, 12, slide)
    const s = at(out, "staff")
    assert.ok(Math.abs(s.x - 4) + Math.abs(s.y - 3) <= 4, "it lands near where it was let go: " + JSON.stringify(s))
})

test("a tile dragged onto another takes its place, and the other goes to the nearest free cells", () => {
    const out = G.move(first, "staff", 9, 2, 12, slide)
    sound(out, 12, slide)
    assert.deepStrictEqual([at(out, "staff").x, at(out, "staff").y], [9, 2])
    assert.ok(!G.same([at(out, "today")], [at(first, "today")]), "today made room")
    // Nothing else moved
    for (const id of ["todos", "system", "facility"]) assert.ok(G.same([at(out, id)], [at(first, id)]), id + " stayed")
})

test("a drag never leaves the rows of the slide", () => {
    const out = G.move(first, "facility", 3, 40, 12, slide)
    sound(out, 12, slide)
})

test("a tile grows only as far as the slide lets it", () => {
    const out = G.resize(first, "system", 3, 4, 12, slide)
    sound(out, 12, slide)
    assert.strictEqual(at(out, "system").h, 3)
    const wide = G.resize(first, "staff", 6, 2, 12, slide)
    sound(wide, 12, slide)
})

test("what grows into a tile's cells makes it step back in whole cells where it stands", () => {
    // The building of a larger lab covers a cell of the note of this machine
    const larger = { blocked: slide.blocked.concat([{ x: 6, y: 2, w: 1, h: 1 }]), rows: 8 }
    const out = G.settle(first, 12, larger)
    sound(out, 12, larger)
    assert.deepStrictEqual([at(out, "system").x, at(out, "system").y, at(out, "system").w, at(out, "system").h], [6, 0, 3, 2])
    // and nobody took another's place
    for (const id of ["todos", "today", "facility", "staff"]) assert.ok(G.same([at(out, id)], [at(first, id)]), id + " stayed")
})

test("a new plate takes the first free room, smaller where it must", () => {
    const open = { blocked: fixed, rows: 8 }
    let r = G.room(first, { w: 3, h: 3, minW: 2, minH: 2 }, 12, open)
    sound(first.concat([{ id: "plate", x: r.x, y: r.y, w: r.w, h: r.h }]), 12, open)
    assert.deepStrictEqual([r.w, r.h], [3, 3])
    // On the full slide only a row is left, beside the title
    r = G.room(first, { w: 3, h: 3, minW: 2, minH: 2 }, 12, slide)
    sound(first.concat([{ id: "plate", x: r.x, y: r.y, w: r.w, h: r.h }]), 12, slide)
    assert.ok(r.w >= 2 && r.h >= 1 && r.y + r.h <= 8, JSON.stringify(r))
})

test("a drag that would push a tile off the slide is not taken", () => {
    // The staff onto the note of this machine, where it covers it and nothing else is free
    const out = G.move(first, "staff", 6, 0, 12, slide)
    sound(out, 12, slide)
})

test("a plate with no room anywhere goes below, where the sheet scrolls", () => {
    const full = { blocked: [{ x: 0, y: 0, w: 12, h: 8 }], rows: 8 }
    const r = G.room([], { w: 3, h: 3, minW: 2, minH: 2 }, 12, full)
    assert.ok(r.y >= 8)
})

test("settling on the slide keeps the order of the list, for the Repeater", () => {
    const out = G.settle(first, 12, slide)
    assert.deepStrictEqual(out.map(t => t.id), first.map(t => t.id))
})

test("same says whether two layouts put everything at the same place", () => {
    assert.ok(G.same(first, first.slice().reverse()))
    assert.ok(!G.same(first, G.move(first, "staff", 9, 2, 12, slide)))
})

test("where the full slide has no room for a note, another grows smaller in whole cells to make it", () => {
    const narrow = { blocked: [{ x: 3, y: 0, w: 9, h: 4 }], rows: 4 }
    const out = G.settle([{ id: "a", x: 0, y: 0, w: 3, h: 4, minW: 3, minH: 2 }, { id: "b", x: 5, y: 0, w: 3, h: 2, minW: 3, minH: 2 }], 12, narrow)
    sound(out, 12, narrow)
    assert.deepStrictEqual([at(out, "a").h, at(out, "b").y, at(out, "b").h], [2, 2, 2])
})

// ------------------------------------------------------------------ The building takes what the notes leave

// The building of the rig's lab: eight networks and the test chamber, measured as ApScene
// measures it, seen at the angle of the picture in three dimensions
const nets = [3, 3, 5, 4, 2, 3, 1, 1]
const parts = nets.map((n, i) => ({ net: "net" + i, list: new Array(n).fill(0) })).concat([{ net: "test chamber", list: [], chamber: true }])
const measures = { gap: 0.4, pad: 0.7, deep: 2.4, wallH: 1.7, baseH: 0.45, street: 1.5, belt: 1.2, chamberW: 3.6 }
const fall = { ux: 0.7071, uy: 0.4082, zy: 0.8165 }
const buildings = [2, 3, 4].map(r => G.rooms(parts, measures, r, fall))
// The sheet's own cells (ApSheet regions): GLaDOS, her note under her, the core, the title along
// the foot; the building keeps off all but her note, and off the column of the stage's cards
const own = [{ x: 0, y: 0, w: 2, h: 4 }, { x: 0, y: 3, w: 3, h: 1 }, { x: 9, y: 0, w: 3, h: 2 }, { x: 7, y: 7, w: 5, h: 1 }]
const keep = own.filter((r, i) => i !== 1).concat([{ x: 9, y: 2, w: 3, h: 4 }])
const open = G.house(g, [], buildings, { keep: keep })
const sheet = { blocked: own, rows: 8, house: { grid: g, buildings: buildings, keep: keep, least: open.k * 0.6 } }
const notes = [
    { id: "todos", x: 0, y: 4, w: 3, h: 4, minW: 3, minH: 2, maxW: 6, maxH: 8 },
    { id: "today", x: 9, y: 2, w: 3, h: 3, minW: 3, minH: 2, maxW: 6, maxH: 8 },
    { id: "system", x: 6, y: 0, w: 3, h: 3, minW: 3, minH: 2, maxW: 6, maxH: 4 },
    { id: "facility", x: 3, y: 0, w: 3, h: 1, minW: 3, minH: 1, maxW: 12, maxH: 8 },
    { id: "staff", x: 3, y: 6, w: 3, h: 2, minW: 3, minH: 2, maxW: 12, maxH: 6 }
]
/// The building as the sheet draws it among these notes, and whether its outline keeps off them
const drawn = layout => G.house(g, layout, buildings, { keep: keep })
const clearOf = (layout, h) => {
    const poly = G.outline(buildings[h.b], G.rect(g, h.x, h.y, h.w, h.h), h.part)
    return layout.concat(keep).every(t => {
        const r = G.rect(g, t.x, t.y, t.w, t.h)
        return !G.convexMeet(poly, [{ x: r.x, y: r.y }, { x: r.x + r.width, y: r.y }, { x: r.x + r.width, y: r.y + r.height }, { x: r.x, y: r.y + r.height }])
    })
}

test("the rooms of a building fill its rectangle as ApScene fills its item, in its middle", () => {
    const b = buildings[0], r = G.rect(g, 2, 1, 7, 6), f = G.fit(b, r)
    const xs = [b.left, b.right].map(x => f.ox + x * f.k), ys = [b.top, b.bottom].map(y => f.oy + y * f.k)
    assert.ok(Math.abs((xs[0] - r.x) - (r.x + r.width - xs[1])) < 0.01, "centred across")
    assert.ok(Math.abs((ys[0] - r.y) - (r.y + r.height - ys[1])) < 0.01, "centred down")
    assert.ok(xs[0] >= r.x - 0.01 && xs[1] <= r.x + r.width + 0.01 && ys[0] >= r.y - 0.01 && ys[1] <= r.y + r.height + 0.01)
    // Drawn smaller, it keeps its middle
    const half = G.fit(b, r, 0.5)
    assert.ok(Math.abs(half.k - f.k / 2) < 1e-9)
    assert.ok(Math.abs((half.ox + (b.left + b.right) / 2 * half.k) - (f.ox + (b.left + b.right) / 2 * f.k)) < 0.01)
})

test("the cells under an outline are those it lies on, with its air around them", () => {
    const r = G.rect(g, 4, 2, 2, 2)
    const box = [{ x: r.x + 10, y: r.y + 10 }, { x: r.x + r.width - 10, y: r.y + 10 }, { x: r.x + r.width - 10, y: r.y + r.height - 10 }, { x: r.x + 10, y: r.y + r.height - 10 }]
    const bits = m => { const out = []; for (let n = 0; n < 96; n++) if (m[n >> 5] & (1 << (n & 31))) out.push((n % 12) + "," + Math.floor(n / 12)); return out.sort() }
    assert.deepStrictEqual(bits(G.covered(g, box, 0)), ["4,2", "4,3", "5,2", "5,3"])
    // 40 pixels of air reach across the gutter into the neighbours, the corners too
    assert.strictEqual(bits(G.covered(g, box, 40)).length, 16)
    assert.deepStrictEqual(bits(G.maskOf(g, [{ x: 4, y: 2, w: 2, h: 2 }])), ["4,2", "4,3", "5,2", "5,3"])
})

test("on the first layout the building is as large as before and touches no note", () => {
    const h = drawn(notes)
    assert.ok(h.k > 40, "k " + h.k)
    assert.ok(clearOf(notes, h))
})

test("the building never lies on a note, wherever the notes stand", () => {
    let layout = notes
    for (const [id, x, y] of [["staff", 9, 2], ["todos", 6, 5], ["system", 0, 4], ["facility", 6, 7], ["today", 3, 0]]) {
        layout = G.move(layout, id, x, y, 12, sheet)
        sound(layout, 12, sheet)
        const h = drawn(layout)
        assert.ok(h && clearOf(layout, h), "after " + id)
        assert.ok(h.k >= sheet.house.least - 1e-9, "it keeps its least scale after " + id)
    }
})

test("the building goes where the notes leave room, near the middle", () => {
    // A wall of notes right of the middle: the building stands left of it
    const wall = [{ id: "a", x: 6, y: 0, w: 3, h: 8 }]
    const h = drawn(wall)
    assert.ok(h && h.x + h.w <= 6 && clearOf(wall, h), JSON.stringify(h))
    // On the empty slide it stands about the middle of the columns it may take
    assert.ok(Math.abs(open.x + open.w / 2 - 4.5) <= 1.5, JSON.stringify(open))
})

test("a note grows larger and smaller, and the building gives way as far as it can", () => {
    for (const n of notes) {
        const t = at(notes, n.id)
        const larger = G.resize(notes, n.id, t.w, t.h + 1, 12, sheet)
        const wider = G.resize(notes, n.id, t.w + 1, t.h, 12, sheet)
        assert.ok(at(larger, n.id).h > t.h || at(wider, n.id).w > t.w, n.id + " grows")
        sound(larger, 12, sheet)
        sound(wider, 12, sheet)
    }
    for (const id of ["todos", "today", "system"]) {
        const t = at(notes, id)
        assert.strictEqual(at(G.resize(notes, id, t.w, t.h - 1, 12, sheet), id).h, t.h - 1, id + " grows smaller")
    }
    // As large as it asks, the building shrinks to its least and no further
    const huge = G.resize(notes, "todos", 6, 8, 12, sheet)
    sound(huge, 12, sheet)
    assert.ok(drawn(huge).k >= sheet.house.least - 1e-9)
})

test("a note goes to most free places of the slide; where it would crowd out the building it lands nearest", () => {
    let landed = 0, places = 0
    for (let y = 0; y + 2 <= 8; y++)
        for (let x = 0; x + 3 <= 12; x++) {
            if (!G.fits({ x: x, y: y, w: 3, h: 2 }, [], 12, sheet)) continue
            places++
            const out = G.move(notes, "staff", x, y, 12, sheet)
            sound(out, 12, sheet)
            assert.ok(G.roomy(out, sheet), "the building keeps its room at " + x + "," + y)
            if (at(out, "staff").x === x && at(out, "staff").y === y) landed++
        }
    assert.ok(landed / places > 0.6, landed + " of " + places)
})

test("a note dropped on another trades places with it", () => {
    const out = G.move(notes, "staff", 9, 2, 12, sheet)
    sound(out, 12, sheet)
    assert.deepStrictEqual([at(out, "staff").x, at(out, "staff").y], [9, 2])
    // The day takes the place the staff left, a row higher where it is taller
    assert.deepStrictEqual([at(out, "today").x, at(out, "today").y], [3, 5])
    for (const id of ["todos", "system", "facility"]) assert.ok(G.same([at(out, id)], [at(notes, id)]), id + " stayed")
})

test("a new plate leaves the building its room", () => {
    const r = G.room(notes, { w: 3, h: 3, minW: 3, minH: 2 }, 12, sheet)
    const out = notes.concat([{ id: "plate", x: r.x, y: r.y, w: r.w, h: r.h }])
    if (r.y + r.h <= 8) { sound(out, 12, sheet); assert.ok(G.roomy(out, sheet)) }
})

test("the ways to draw the building are worked out once for a grid", () => {
    assert.strictEqual(G.spots(g, buildings), G.spots(g, buildings))
    const t = Date.now()
    for (let i = 0; i < 20; i++) G.move(notes, "staff", i % 9, (i * 3) % 7, 12, sheet)
    assert.ok(Date.now() - t < 2000, "twenty moves took " + (Date.now() - t) + " ms")
})

test("the ways to draw the building come best first, each once, though only the blocks are sorted", () => {
    const list = G.spots(g, buildings), seen = new Set()
    let last = Infinity
    for (let i = 0; i < list.length; i++) {
        const s = G.spot(list, i)
        assert.ok(s.score <= last + 1e-9, "the " + i + "th is better than the one before it")
        assert.ok(Math.abs(s.k - G.fit(buildings[s.b], G.rect(g, s.x, s.y, s.w, s.h), s.part).k) < 1e-9)
        last = s.score
        seen.add([s.x, s.y, s.w, s.h, s.b, s.part].join())
    }
    assert.strictEqual(seen.size, list.length)
    assert.strictEqual(G.spot(list, list.length), null)
})

// ------------------------------------------------------------------ Notes at a machine
const bounds = { x: g.left, y: g.top, width: g.width, height: g.height }
const tile = (x, y, w, h) => { const r = G.rect(g, x, y, w, h); return { x: r.x, y: r.y, width: r.width, height: r.height } }

test("a note near a free point stands on a cross, near the point and clear of what is taken", () => {
    const taken = [tile(0, 0, 3, 4), tile(6, 0, 3, 3)]
    const p = { x: 800, y: 500 }
    const r = G.label(g, p, 220, 70, taken, bounds)
    assert.ok(r.on)
    assert.ok(taken.every(t => !G.meets(r, t, 0)))
    assert.ok([...Array(12).keys()].some(c => G.lineX(g, c) === r.x || G.lineX(g, c + 1) - g.gap === r.x + r.width))
    assert.ok(G.reach(p, r) <= 2.6 * g.pitchY, JSON.stringify(r))
})

test("a note whose machine is ringed by what is taken goes off the grid, but never onto it", () => {
    // Everything taken but a narrow lane right of the point
    const p = { x: 700, y: 600 }
    const taken = [{ x: 0, y: 0, width: 1920, height: 520 }, { x: 0, y: 690, width: 1920, height: 400 }, { x: 0, y: 520, width: 690, height: 170 }]
    const r = G.label(g, p, 200, 60, taken, bounds)
    assert.ok(taken.every(t => !G.meets(r, t, 0)), JSON.stringify(r))
    assert.ok(r.x >= bounds.x && r.x + r.width <= bounds.x + bounds.width)
})

test("a note never leaves the slide", () => {
    for (const p of [{ x: 45, y: 45 }, { x: 1875, y: 45 }, { x: 1875, y: 1000 }, { x: 45, y: 1000 }]) {
        const r = G.label(g, p, 300, 90, [], bounds)
        assert.ok(r.x >= bounds.x && r.y >= bounds.y && r.x + r.width <= bounds.x + bounds.width && r.y + r.height <= bounds.y + bounds.height, JSON.stringify(r))
    }
})

test("a leader goes up or down to the note and then across to its near edge", () => {
    let l = G.leader({ x: 100, y: 400 }, { x: 50, y: 200, width: 200, height: 60 })
    assert.deepStrictEqual(l.end, { x: 100, y: 260 })
    l = G.leader({ x: 100, y: 400 }, { x: 300, y: 200, width: 200, height: 60 })
    assert.deepStrictEqual([l.corner.x, l.end.x], [100, 300])
    assert.ok(l.end.y > 200 && l.end.y < 260)
})

console.log(passed + " passed, " + failed + " failed")
process.exit(failed > 0 ? 1 : 0)
