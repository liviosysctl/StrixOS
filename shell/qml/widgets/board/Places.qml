// Which widget stands on which cells of a board, as plain data: it takes the layout over, finds free
// room, moves, swaps, adds and takes off, and tells every change with changed(layout).
import QtQuick
import qs.widgets

QtObject {
    id: root

    required property int columns
    required property int rows
    /// The board has its size: before that nothing can be placed
    property bool ready: false
    property var layout: []
    signal changed(var layout)
    /// The layout was taken over
    signal loaded()

    // What the entries hold beside their place: the model keeps only plain values
    property var extras: ({})
    // What was last told: the owner handing the same layout back changes nothing
    property string told: ""
    /// Entries that found no room on this screen: they are not shown, and stay in the layout
    property var waiting: []
    /// The cells in use, as plain rectangles
    property var ground: []

    onLayoutChanged: if (ready && JSON.stringify(layout || []) !== told) load()
    onReadyChanged: if (ready) load()
    onColumnsChanged: if (ready) refit.restart()
    onRowsChanged: if (ready) refit.restart()
    readonly property Timer refit: Timer { interval: 200; onTriggered: root.load() }

    readonly property ListModel cells: ListModel {}

    /// Takes the layout over. What stands already stays and moves; a widget that would lie outside of
    /// this screen (the layout is from a larger one) is shown in the next free place, or waits
    function load() {
        const wanted = layout || [], ex = {}, stay = {}
        for (const e of wanted) stay[e.id] = e.type
        for (let i = cells.count - 1; i >= 0; i--) if (stay[cells.get(i).wid] !== cells.get(i).type) cells.remove(i)
        const outside = []
        for (const e of wanted) ex[e.id] = { props: e.props || {}, source: e.source || "" }
        extras = ex
        for (const e of wanted) {
            const k = Kinds.of(e.type), s = k ? Kinds.sizes[k.sizes[0]] : { w: 4, h: 2 }
            const c = { wid: e.id, type: e.type, col: e.col || 0, row: e.row || 0, w: Math.max(1, e.w || s.w), h: Math.max(1, e.h || s.h) }
            const at = indexOf(e.id)
            if (c.col + c.w > columns || c.row + c.h > rows) { outside.push(c); if (at >= 0) cells.remove(at) }
            else if (at >= 0) cells.set(at, c)
            else cells.append(c)
        }
        const late = []
        for (const c of outside) {
            c.w = Math.min(c.w, columns)
            c.h = Math.min(c.h, rows)
            const place = room(c.w, c.h)
            if (!place) { late.push(wanted.find(e => e.id === c.wid)); continue }
            c.col = place[0]
            c.row = place[1]
            cells.append(c)
        }
        waiting = late
        told = JSON.stringify(wanted)
        trace()
        loaded()
    }
    function tell() {
        const out = []
        for (let i = 0; i < cells.count; i++) {
            const c = cells.get(i), ex = extras[c.wid] || {}
            const e = { id: c.wid, type: c.type, col: c.col, row: c.row, w: c.w, h: c.h }
            if (ex.source) e.source = ex.source
            if (ex.props && Object.keys(ex.props).length) e.props = ex.props
            out.push(e)
        }
        for (const e of waiting) out.push(e)
        told = JSON.stringify(out)
        trace()
        changed(out)
    }
    function trace() {
        const out = []
        for (let i = 0; i < cells.count; i++) { const c = cells.get(i); out.push({ col: c.col, row: c.row, w: c.w, h: c.h }) }
        ground = out
    }
    function indexOf(id) {
        for (let i = 0; i < cells.count; i++) if (cells.get(i).wid === id) return i
        return -1
    }
    /// The widgets that lie on the cells col, row, w, h, but for `except`; null outside of the board
    function on(col, row, w, h, except) {
        if (col < 0 || row < 0 || col + w > columns || row + h > rows) return null
        const out = []
        for (let i = 0; i < cells.count; i++) {
            const c = cells.get(i)
            if (c.wid !== except && col < c.col + c.w && c.col < col + w && row < c.row + c.h && c.row < row + h) out.push(c)
        }
        return out
    }
    function free(col, row, w, h, except) { const o = on(col, row, w, h, except); return o !== null && o.length === 0 }
    /// The widget a moved one would change places with: one alone, of the same size
    function other(id, col, row, w, h) {
        const o = id ? on(col, row, w, h, id) : null
        return o && o.length === 1 && o[0].w === w && o[0].h === h && o[0].col === col && o[0].row === row ? o[0].wid : ""
    }
    /// The first free room for w by h cells, column by column, or null
    function room(w, h) {
        for (let col = 0; col + w <= columns; col++) for (let row = 0; row + h <= rows; row++) if (free(col, row, w, h, "")) return [col, row]
        return null
    }
    /// Puts a new widget there, or into the first free room. Its id, or "" when there is none
    function place(type, w, h, col, row) {
        const spot = col === undefined ? room(w, h) : free(col, row, w, h, "") ? [col, row] : null
        if (!spot) return ""
        let id = type, n = 2
        while (indexOf(id) >= 0 || waiting.some(e => e.id === id)) id = type + "-" + n++
        cells.append({ wid: id, type: type, col: spot[0], row: spot[1], w: w, h: h })
        tell()
        return id
    }
    function drop(id) {
        const i = indexOf(id)
        if (i < 0) return
        cells.remove(i)
        // Room for one that waits
        waiting = waiting.filter(e => {
            const w = Math.min(e.w || 4, columns), h = Math.min(e.h || 2, rows), spot = room(w, h)
            if (spot) cells.append({ wid: e.id, type: e.type, col: spot[0], row: spot[1], w: w, h: h })
            return !spot
        })
        tell()
    }
    /// Moves or sizes a widget where its new cells are free, or changes places with one of its size
    function put(id, col, row, w, h) {
        const i = indexOf(id)
        if (i < 0 || w < 1 || h < 1) return false
        const c = cells.get(i), from = { col: c.col, row: c.row }
        if (c.col === col && c.row === row && c.w === w && c.h === h) return true
        const swap = other(id, col, row, w, h)
        if (!swap && !free(col, row, w, h, id)) return false
        cells.set(i, { col: col, row: row, w: w, h: h })
        if (swap) cells.set(indexOf(swap), from)
        tell()
        return true
    }
    /// Keeps an option of a widget; undefined takes it back to what it is by itself
    function setOption(id, key, value) {
        const ex = Object.assign({}, extras), mine = ex[id] || { props: {}, source: "" }
        const props = Object.assign({}, mine.props)
        if (value === undefined) delete props[key]; else props[key] = value
        ex[id] = { props: props, source: mine.source }
        extras = ex
        tell()
    }
}
