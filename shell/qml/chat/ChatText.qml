// What one of the staff wrote, as it is read. A piece that did not change stays as it is drawn while
// the end is still being written. Text is marked over all pieces, by the pointer or, with the focus,
// by the arrows; passages with a remark are laid under with the accent.
//   ChatText { width: 600; source: message.text; marks: [{ quote, nth }] }
import QtQuick
import Strix
import "../StrixAppMarkdown.js" as Markdown
import "ChatReading.js" as Reading

FocusScope {
    id: root

    property string source
    /// A file that is no Markdown: its lines as they are
    property bool plain: false
    /// A page of a file, with larger headings
    property bool page: false
    /// The passages with a remark: [{ key, quote, nth }]
    property var marks: []
    readonly property alias picker: picker
    /// Something new is being marked here: what is marked elsewhere is let go
    signal picking()
    /// The pointer was let go, or the keys marked something
    signal picked()
    signal followed(string link)
    /// The arrows want to leave the text: -1 upwards, 1 downwards
    signal beyond(int way)
    /// The pieces stand in new places
    signal placed()

    property var pieces: []
    implicitHeight: all.implicitHeight

    onSourceChanged: root.cut()
    onPlainChanged: root.cut()
    onMarksChanged: root.lay()
    Component.onCompleted: root.cut()
    function cut() {
        const fresh = root.source === "" ? [] : root.plain ? [{ type: "code", text: root.source }] : Reading.pieces(Markdown.blocks(root.source))
        const now = Reading.kept(root.pieces, fresh)
        while (rows.count > now.length) rows.remove(rows.count - 1)
        root.pieces = now
        while (rows.count < now.length) rows.append({ row: rows.count })
        if (root.marks.length > 0) root.lay()
    }

    // ------------------------------------------------------------------ passages
    function texts() {
        const out = []
        for (let i = 0; i < parts.count; i++) { const p = parts.itemAt(i); out.push(p && p.words ? p.words.getText(0, p.words.length) : "") }
        return out
    }
    function lay() {
        const spans = [], words = root.marks.length > 0 ? root.texts() : []
        for (const m of root.marks) for (const s of Reading.locate(words, m.quote, m.nth)) (spans[s.piece] = spans[s.piece] || []).push(s)
        for (let i = 0; i < parts.count; i++) { const p = parts.itemAt(i); if (p && (spans[i] || p.spans.length > 0)) p.spans = spans[i] || [] }
    }
    /// Where the line ends in which a passage begins; null when it is not in this text
    function spot(quote, nth) {
        const at = Reading.locate(root.texts(), quote, nth)[0]
        if (!at) return null
        const w = parts.itemAt(at.piece).words, r = w.positionToRectangle(at.from)
        return w.mapToItem(root, w.positionToRectangle(w.positionAt(w.width, r.y + r.height / 2)).x, r.y)
    }
    /// What is marked now, as a passage: { quote, nth }
    function passage() {
        picker.widen()
        const quote = picker.text(false).trim()
        return quote === "" ? null : { quote: quote, nth: Reading.which(root.texts(), quote, picker.first.piece, picker.first.at) }
    }
    /// Where the marked words end, for the button beside them
    function end() {
        const w = picker.words(picker.last.piece)
        if (!w) return Qt.point(0, 0)
        const r = w.positionToRectangle(picker.last.at)
        return w.mapToItem(root, r.x, r.y + r.height)
    }

    ListModel { id: rows }
    ChatPicker { id: picker; pieces: parts }
    property double doubled: 0

    Column {
        id: all
        width: root.width
        onPositioningComplete: root.placed()
        Repeater {
            id: parts
            model: rows
            ChatPiece {
                id: part
                required property int index
                width: root.width
                page: root.page
                piece: root.pieces[part.index] || ({ type: "text", text: "" })
                over: part.index > 0 ? root.pieces[part.index - 1] || null : null
                onFollowed: link => root.followed(link)
                onPressed: (x, y, extend) => {
                    root.picking()
                    // A third press takes the whole piece
                    if (Date.now() - root.doubled < 400) picker.whole(part.index)
                    else picker.press(part.index, x, y, extend)
                }
                onDragged: (x, y) => picker.drag(part.words, x, y)
                onReleased: root.picked()
                onDoubled: (x, y) => { root.doubled = Date.now(); picker.word(part.index, x, y) }
            }
        }
    }

    // ------------------------------------------------------------------ the keys
    readonly property Item at: picker.words(picker.to.piece)
    readonly property rect cursor: { picker.to; return root.activeFocus && root.at ? root.at.mapToItem(root, root.at.positionToRectangle(picker.to.at)) : Qt.rect(0, 0, 0, 0) }
    Rectangle { visible: root.activeFocus; x: root.cursor.x; y: root.cursor.y; width: Theme.lineBold; height: root.cursor.height; color: Theme.focus }
    Accessible.role: Accessible.StaticText
    Accessible.name: root.source
    /// The keys come in from above (1) or from below (-1)
    function enter(way) {
        root.picking()
        const i = way > 0 ? picker.beside(-1, 1) : picker.beside(parts.count, -1)
        if (i < 0) return false
        const at = { piece: i, at: way > 0 ? 0 : picker.words(i).length }
        picker.set(at, at)
        root.forceActiveFocus()
        return true
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_A && event.modifiers === Qt.ControlModifier) { picker.all(); root.picked(); event.accepted = true; return }
        const way = { [Qt.Key_Up]: -1, [Qt.Key_Left]: -1, [Qt.Key_Down]: 1, [Qt.Key_Right]: 1, [Qt.Key_Home]: 0, [Qt.Key_End]: 0 }[event.key]
        if (way === undefined || event.modifiers & Qt.AltModifier) return
        const extend = (event.modifiers & Qt.ShiftModifier) !== 0
        if (picker.step(event.key, extend, (event.modifiers & Qt.ControlModifier) !== 0)) root.picked()
        else if (way !== 0 && !extend) root.beyond(way)
        event.accepted = true
    }
}
