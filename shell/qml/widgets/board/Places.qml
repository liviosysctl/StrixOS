// Which widget stands on which cells of a board, as plain data: it takes the layout over, finds free
// room, moves, swaps, adds and takes off, and tells every change with changed(layout).
import QtQuick
import qs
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
    /// this screen (the layout is from a larger one) or on another is shown in the next free place, or
    /// waits. Its entry keeps the place it had (`home`) until somebody moves it, so a screen that is
    /// small for a while changes nothing for good
    function load() {
        const wanted = layout || [], ex = {}, stay = {}, taken = [], outside = [], late = []
        for (const e of wanted) stay[e.id] = e.type
        for (let i = cells.count - 1; i >= 0; i--) if (stay[cells.get(i).wid] !== cells.get(i).type) cells.remove(i)
        for (const e of wanted) ex[e.id] = { props: e.props || {}, source: e.source || "", home: null }
        extras = ex
        const stand = c => {
            const at = indexOf(c.wid)
            if (at >= 0) cells.set(at, c); else cells.append(c)
            taken.push(c)
        }
        for (const e of wanted) {
            const c = cell(e)
            if (c.col < 0 || c.row < 0 || c.col + c.w > columns || c.row + c.h > rows || taken.some(t => meet(t, c.col, c.row, c.w, c.h))) outside.push(e)
            else stand(c)
        }
        for (const e of outside) {
            const c = cell(e), w = Math.min(c.w, columns), h = Math.min(c.h, rows), i = indexOf(e.id)
            // One that found a place already stays there, whatever became free beside it
            const now = i >= 0 ? cells.get(i) : null
            const stays = now && now.w === w && now.h === h && now.col + w <= columns && now.row + h <= rows && !taken.some(t => meet(t, now.col, now.row, w, h))
            const place = stays ? [now.col, now.row] : gap(taken, w, h)
            if (place) {
                ex[e.id].home = { col: c.col, row: c.row, w: c.w, h: c.h }
                stand({ wid: c.wid, type: c.type, col: place[0], row: place[1], w: w, h: h })
            } else {
                late.push(e)
                if (i >= 0) cells.remove(i)
            }
        }
        waiting = late
        told = JSON.stringify(wanted)
        trace()
        loaded()
    }
    /// An entry as a cell of the model, with what it leaves out
    function cell(e) {
        const k = Kinds.of(e.type), s = k ? Kinds.sizes[k.sizes[0]] : { w: 4, h: 2 }
        return { wid: e.id, type: e.type, col: e.col || 0, row: e.row || 0, w: Math.max(1, e.w || s.w), h: Math.max(1, e.h || s.h) }
    }
    function tell() {
        const out = []
        for (let i = 0; i < cells.count; i++) {
            const c = cells.get(i), ex = extras[c.wid] || {}, at = ex.home || c
            const e = { id: c.wid, type: c.type, col: at.col, row: at.row, w: at.w, h: at.h }
            if (ex.source) e.source = ex.source
            if (ex.props && Object.keys(ex.props).length) e.props = ex.props
            out.push(e)
        }
        for (const e of waiting) out.push(e)
        told = JSON.stringify(out)
        trace()
        changed(out)
    }
    /// Somebody gave a widget its place: that is where it belongs now
    function settle(id) { if (extras[id]) extras[id].home = null }
    function trace() {
        const out = []
        for (let i = 0; i < cells.count; i++) { const c = cells.get(i); out.push({ col: c.col, row: c.row, w: c.w, h: c.h }) }
        ground = out
    }
    function indexOf(id) {
        for (let i = 0; i < cells.count; i++) if (cells.get(i).wid === id) return i
        return -1
    }
    function meet(c, col, row, w, h) { return col < c.col + c.w && c.col < col + w && row < c.row + c.h && c.row < row + h }
    /// The widgets that lie on the cells col, row, w, h, but for `except`; null outside of the board
    function on(col, row, w, h, except) {
        if (col < 0 || row < 0 || col + w > columns || row + h > rows) return null
        const out = []
        for (let i = 0; i < cells.count; i++) {
            const c = cells.get(i)
            if (c.wid !== except && meet(c, col, row, w, h)) out.push(c)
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
    function room(w, h) { return gap(ground, w, h) }
    function gap(taken, w, h) {
        for (let col = 0; col + w <= columns; col++) for (let row = 0; row + h <= rows; row++) if (!taken.some(t => meet(t, col, row, w, h))) return [col, row]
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
        Sounds.play("add")
        return id
    }
    function drop(id) {
        const i = indexOf(id)
        if (i < 0) return
        cells.remove(i)
        trace()
        // Room for one that waits
        waiting = waiting.filter(e => {
            const c = cell(e), w = Math.min(c.w, columns), h = Math.min(c.h, rows), spot = room(w, h)
            if (!spot) return true
            extras[e.id].home = { col: c.col, row: c.row, w: c.w, h: c.h }
            cells.append({ wid: e.id, type: e.type, col: spot[0], row: spot[1], w: w, h: h })
            trace()
            return false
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
        settle(id)
        if (swap) { cells.set(indexOf(swap), from); settle(swap) }
        tell()
        return true
    }
    /// Keeps an option of a widget; undefined takes it back to what it is by itself
    function setOption(id, key, value) {
        const ex = Object.assign({}, extras), mine = ex[id]
        if (!mine && indexOf(id) < 0) return
        const props = Object.assign({}, mine ? mine.props : {})
        if (value === undefined) delete props[key]; else props[key] = value
        ex[id] = { props: props, source: mine ? mine.source : "", home: mine ? mine.home : null }
        extras = ex
        tell()
    }
}
