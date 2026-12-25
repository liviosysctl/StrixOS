// Marks text over the pieces of one answer (ChatText), with the pointer or with the keys: where the
// mark began, where it is now, and the letters between. Qt marks inside one TextEdit only.
import QtQuick
import "ChatReading.js" as Reading

QtObject {
    id: root

    /// The pieces, as a Repeater of ChatPiece
    required property Repeater pieces
    /// { piece, at }: where it began, and where the pointer or the cursor stands
    property var from: ({ piece: 0, at: 0 })
    property var to: ({ piece: 0, at: 0 })
    readonly property bool some: root.from.piece !== root.to.piece || root.from.at !== root.to.at
    readonly property bool forward: root.to.piece > root.from.piece || root.to.piece === root.from.piece && root.to.at >= root.from.at
    readonly property var first: root.forward ? root.from : root.to
    readonly property var last: root.forward ? root.to : root.from

    function words(i) { const p = root.pieces.itemAt(i); return p ? p.words : null }
    function set(from, to) { root.from = from; root.to = to; root.show() }
    function clear() { if (root.some) root.set(root.to, root.to) }
    /// To whole words at both ends
    function widen() {
        const a = root.first, b = root.last, first = root.words(a.piece), last = root.words(b.piece)
        if (!root.some || !first || !last) return
        const from = Reading.words(first.getText(0, first.length), a.at, a.piece === b.piece ? b.at : first.length)[0]
        const to = Reading.words(last.getText(0, last.length), a.piece === b.piece ? a.at : 0, b.at)[1]
        root.set({ piece: a.piece, at: from }, { piece: b.piece, at: to })
    }
    function show() {
        for (let i = 0; i < root.pieces.count; i++) {
            const piece = root.pieces.itemAt(i)
            if (!piece) continue
            const inside = root.some && i >= root.first.piece && i <= root.last.piece
            piece.covered = inside && !piece.words
            if (!piece.words) continue
            if (inside) piece.words.select(i === root.first.piece ? root.first.at : 0, i === root.last.piece ? root.last.at : piece.words.length)
            else piece.words.deselect()
        }
    }
    /// The words that are marked, each piece on a line of its own. `whole`: with the marks of lists
    /// and with the tables between, for the clipboard
    function text(whole) {
        if (!root.some) return ""
        const out = []
        for (let i = root.first.piece; i <= root.last.piece; i++) {
            const piece = root.pieces.itemAt(i)
            if (!piece) continue
            const from = i === root.first.piece ? root.first.at : 0
            if (!piece.words) { if (whole && piece.piece.head) out.push([piece.piece.head].concat(piece.piece.rows).map(r => r.join("\t")).join("\n")); continue }
            const said = piece.words.getText(from, i === root.last.piece ? root.last.at : piece.words.length).replace(/[\u2028\u2029]/g, "\n").replace(/\u00a0/g, " ")
            out.push(whole && piece.type === "item" && from === 0 ? "  ".repeat(piece.piece.depth) + (piece.piece.mark === "•" ? "-" : piece.piece.mark) + " " + said : said)
        }
        return out.join("\n")
    }

    // ------------------------------------------------------------------ the pointer
    function press(piece, x, y, extend) {
        const at = { piece: piece, at: root.words(piece).positionAt(x, y) }
        root.set(extend ? root.from : at, at)
    }
    /// The pointer is at x, y of `item`, the piece it was pressed on or beside it
    function drag(item, x, y) {
        let best = -1, spot = null
        for (let i = 0; i < root.pieces.count; i++) {
            const piece = root.pieces.itemAt(i)
            if (!piece || !piece.words) continue
            const p = item.mapToItem(piece, x, y)
            if (p.y < 0 && best >= 0) break
            best = i
            spot = p
        }
        if (best < 0) return
        const w = root.words(best), p = root.pieces.itemAt(best).mapToItem(w, spot.x, spot.y)
        root.set(root.from, { piece: best, at: p.y < 0 ? 0 : p.y > w.height ? w.length : w.positionAt(p.x, p.y) })
    }
    function word(piece, x, y) {
        const w = root.words(piece)
        w.cursorPosition = w.positionAt(x, y)
        w.selectWord()
        root.set({ piece: piece, at: w.selectionStart }, { piece: piece, at: w.selectionEnd })
    }
    function whole(piece) { root.set({ piece: piece, at: 0 }, { piece: piece, at: root.words(piece).length }) }
    function all() {
        const some = []
        for (let i = 0; i < root.pieces.count; i++) if (root.words(i)) some.push(i)
        if (some.length > 0) root.set({ piece: some[0], at: 0 }, { piece: some[some.length - 1], at: root.words(some[some.length - 1]).length })
    }

    // ------------------------------------------------------------------ the keys
    function beside(piece, way) {
        for (let i = piece + way; i >= 0 && i < root.pieces.count; i += way) if (root.words(i)) return i
        return -1
    }
    /// Moves the cursor as `key` says; false when it would leave the text. `far`: by words
    function step(key, extend, far) {
        const w = root.words(root.to.piece)
        if (!w) { const i = root.beside(-1, 1); if (i < 0) return false; root.set({ piece: i, at: 0 }, { piece: i, at: 0 }); return true }
        const here = root.to, r = w.positionToRectangle(here.at)
        let to = null
        if (key === Qt.Key_Left || key === Qt.Key_Right) {
            const way = key === Qt.Key_Right ? 1 : -1
            let at = here.at + way
            if (far) { const t = w.getText(0, w.length); while (at > 0 && at < w.length && !(/\s/.test(t[at - 1]) && /\S/.test(t[at]))) at += way }
            if (at >= 0 && at <= w.length) to = { piece: here.piece, at: at }
            else { const i = root.beside(here.piece, way); if (i >= 0) to = { piece: i, at: way > 0 ? 0 : root.words(i).length } }
        } else if (key === Qt.Key_Up || key === Qt.Key_Down) {
            const way = key === Qt.Key_Down ? 1 : -1, y = r.y + r.height / 2 + way * 22
            if (y > 0 && y < w.height) to = { piece: here.piece, at: w.positionAt(r.x, y) }
            else { const i = root.beside(here.piece, way); if (i >= 0) { const n = root.words(i), x = w.mapToItem(n, r.x, 0).x; to = { piece: i, at: n.positionAt(x, way > 0 ? 4 : n.height - 4) } } }
        } else if (key === Qt.Key_Home) to = { piece: here.piece, at: w.positionAt(0, r.y + r.height / 2) }
        else if (key === Qt.Key_End) to = { piece: here.piece, at: w.positionAt(w.width, r.y + r.height / 2) }
        if (!to) return false
        root.set(extend ? root.from : to, to)
        return true
    }
}
