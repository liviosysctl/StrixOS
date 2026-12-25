// The notes of Aperture's slide on their grid (ApSheet): the board lies on the grid cell for
// cell. Only where GLaDOS put more plates than the slide holds does it scroll, a whole row at a
// time. While the notes are arranged one is carried from cell to cell under the pointer: a frame
// shows where the hand is, blue where the note lands when it is let go, faint where it cannot
// stand, and each new cell is heard, so the grid is felt under the hand and not only seen.
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: board

    required property var sheet
    readonly property var ap: sheet.ap
    /// What lies over the notes now, as rectangles of the slide: a note that meets one of `over`
    /// steps back, the whole note, never a part. One whose upper part lies under `card` moves down
    /// from under it where that leaves it room for something, and else steps back too
    property var over: []
    property var card: null

    readonly property alias count: tiles.count
    function itemAt(i) { return tiles.itemAt(i) }
    /// The note with that id, or null; and with that id or of that kind
    function find(id) {
        for (let i = 0; i < tiles.count; i++) { const t = tiles.itemAt(i); if (t && t.tileId === id) return t }
        return null
    }
    function findKind(kind) {
        for (let i = 0; i < tiles.count; i++) { const t = tiles.itemAt(i); if (t && (t.tileId === kind || t.spec.kind === kind)) return t }
        return null
    }
    /// How far it is scrolled, in pixels and in rows
    readonly property alias scrolled: scroller.contentY
    readonly property int scrolledRows: Math.round(scroller.contentY / sheet.grid.pitchY)
    /// The rectangle a note takes on the slide right now
    function rectOf(t) { return Qt.rect(scroller.x + t.x, scroller.y + t.y - scroller.contentY, t.width, t.height) }

    /// The cells what is held is over right now, { x, y, w, h }: where the pointer has carried
    /// it, whether it can stand there or not; and when the last tick was heard, never more than
    /// one in 70 ms
    property var wanted: null
    property double lastTick: 0
    function reach(next) {
        const was = board.wanted
        board.wanted = next
        if (!was || Grid.sameCells(was, next)) return
        const t = Date.now()
        if (t - board.lastTick < 70) return
        board.lastTick = t
        ApStage.sound("tick")
    }

    Flickable {
        id: scroller
        x: board.sheet.grid.left
        y: board.sheet.grid.top
        width: board.sheet.grid.width
        height: board.sheet.grid.height
        contentHeight: Grid.lineY(board.sheet.grid, rows) - board.sheet.grid.top - board.sheet.grid.gap
        clip: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        interactive: board.ap.held === "" && contentHeight > height + 1
        onMovementEnded: contentY = Math.max(0, Math.min(contentHeight - height, Math.round(contentY / board.sheet.grid.pitchY) * board.sheet.grid.pitchY))
        readonly property int rows: Math.max(board.sheet.gridRows, Grid.rows(board.ap.preview || board.ap.shown))

        Repeater {
            id: tiles
            model: board.ap.ids
            ApTile {
                id: tile
                required property string modelData
                readonly property string tileId: modelData
                ap: board.ap
                spec: board.ap.specOf(modelData) || { title: "", kind: "" }
                place: board.ap.placeOf(modelData)
                grid: board.sheet.grid
                editing: board.ap.editing
                number: board.ap.numberOf(modelData)
                /// Where it stands on the slide
                readonly property var spot: board.sheet.cells(place.x, place.y, place.w, place.h)
                /// Whether it meets a rectangle, its words standing `inside` units in its cells
                function meets(r, inside) {
                    const i = inside || 0
                    return spot.x + i < r.x + r.width && r.x < spot.x + spot.width - i && spot.y + i < r.y + r.height && r.y < spot.y + spot.height - i
                }
                readonly property real covered: board.card !== null && meets(board.card, ApStyle.px(14)) ? board.card.y + board.card.height + ApStyle.px(4) - spot.y : 0
                readonly property bool room: covered > 0 && spot.height - covered >= ApStyle.px(230)
                pushed: room ? covered : 0
                readonly property bool yields: board.over.some(r => meets(r, 0)) || (covered > 0 && !room)
                opacity: yields ? 0 : 1
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: ApStyle.ms(260) } }
                // The cells it was last carried to: the layout is worked out anew only when the
                // pointer enters other cells, not at every pixel it moves
                property var carried: null
                onGrabbed: {
                    board.ap.held = modelData
                    board.ap.preview = board.ap.shown
                    board.wanted = { x: place.x, y: place.y, w: place.w, h: place.h }
                    carried = null
                }
                function carry(to, next) {
                    if (carried && Grid.sameCells(to, carried)) return
                    carried = to
                    board.reach(to)
                    board.ap.preview = next(to)
                }
                onDragged: (px, py) => {
                    const g = board.sheet.grid
                    carry({ x: Math.max(0, Math.min(board.ap.columns - place.w, Grid.column(g, g.left + px))), y: Math.max(0, Grid.row(g, g.top + py)), w: place.w, h: place.h },
                        to => Grid.move(board.ap.shown, modelData, to.x, to.y, board.ap.columns, board.ap.slide))
                }
                onSized: (pw, ph) => {
                    const g = board.sheet.grid
                    carry({ x: place.x, y: place.y, w: Math.max(1, Math.min(board.ap.columns - place.x, Math.round((pw + g.gap) / g.pitchX))), h: Math.max(1, Math.round((ph + g.gap) / g.pitchY)) },
                        to => Grid.resize(board.ap.shown, modelData, to.w, to.h, board.ap.columns, board.ap.slide))
                }
                onReleased: {
                    const moved = !!board.ap.preview && !Grid.same(board.ap.preview, board.ap.shown)
                    if (board.ap.preview) board.ap.layout = board.ap.preview
                    board.ap.preview = null
                    board.ap.held = ""
                    board.wanted = null
                    board.ap.save()
                    // It settles on its cells: heard, and its corners light on their crosses
                    ApStage.sound(moved ? "place" : "click")
                    board.sheet.land(tile.spot)
                }
                onExpand: board.ap.expanded = modelData
                onRemove: board.ap.removeTile(modelData)
            }
        }
    }

    // Where what is held is right now, cell by cell under the hand
    Rectangle {
        id: hand
        readonly property var now: board.wanted
        readonly property rect spot: now ? board.sheet.cells(now.x, now.y - board.scrolledRows, now.w, now.h) : Qt.rect(0, 0, 0, 0)
        readonly property bool lands: {
            const t = now && board.ap.preview ? board.ap.preview.find(o => o.id === board.ap.held) : null
            return !!t && Grid.sameCells(t, now)
        }
        visible: now !== null
        x: spot.x
        y: spot.y
        width: spot.width
        height: spot.height
        Behavior on x { enabled: hand.visible; NumberAnimation { duration: ApStyle.ms(90); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: hand.visible; NumberAnimation { duration: ApStyle.ms(90); easing.type: Easing.OutCubic } }
        Behavior on width { enabled: hand.visible; NumberAnimation { duration: ApStyle.ms(90); easing.type: Easing.OutCubic } }
        Behavior on height { enabled: hand.visible; NumberAnimation { duration: ApStyle.ms(90); easing.type: Easing.OutCubic } }
        color: ApStyle.alpha(lands ? ApStyle.blue : ApStyle.ink, 0.06)
        border.width: Math.max(1, Math.round(2 * ApStyle.u))
        border.color: ApStyle.alpha(lands ? ApStyle.blue : ApStyle.ink, lands ? 0.9 : 0.4)
    }
}
