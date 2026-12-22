// One widget on the board: the frosted glass under it, the widget itself, the edges that size it and,
// while the desktop is arranged, the buttons that take it off and open its options.
// It follows the pointer freely and lets go onto whole cells. While it is pulled the widget lays
// itself out for the cells it would cover.
import QtQuick
import Strix
import qs
import qs.widgets

FocusScope {
    id: slot

    required property var board
    required property string wid
    required property string type
    required property int col
    required property int row
    required property int w
    required property int h

    readonly property var kind: Kinds.of(type)
    readonly property var extra: board.places.extras[wid] || ({})
    readonly property string source: extra.source || (kind ? String(Kinds.url(kind)) : "")
    readonly property bool sets: !!kind && Kinds.has(type) && !extra.source
    readonly property int minW: kind ? Kinds.least(kind)[0] : 1
    readonly property int minH: kind ? Kinds.least(kind)[1] : 1
    readonly property int maxW: Math.max(minW, Math.min(board.columns, kind ? Kinds.most(kind)[0] : board.columns))
    readonly property int maxH: Math.max(minH, Math.min(board.rows, kind ? Kinds.most(kind)[1] : board.rows))
    readonly property int step: board.step

    property bool held: false
    onHeldChanged: board.holding += held ? 1 : -1
    Component.onDestruction: if (held) board.holding -= 1
    /// The cells it covers, or would cover while it is pulled
    property int liveW: w
    property int liveH: h
    /// Where a pull began, and the cells it would land on
    property var start: null
    property var landing: null
    /// The edge or corner that is lit: -1 left or top, 1 right or bottom, 0 neither
    property int litX: 0
    property int litY: 0
    property bool lit: false
    readonly property Item item: loader.item
    readonly property real corner: loader.item && loader.item.radius !== undefined ? loader.item.radius : Theme.radiusLg

    x: col * step
    y: row * step
    width: w * step - Theme.space2
    height: h * step - Theme.space2
    z: held ? 3 : board.sheetFor === wid ? 2 : 1

    component Settle: NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    Behavior on x { enabled: !slot.held && slot.board.settled; Settle {} }
    Behavior on y { enabled: !slot.held && slot.board.settled; Settle {} }
    Behavior on width { enabled: !slot.held && slot.board.settled; Settle {} }
    Behavior on height { enabled: !slot.held && slot.board.settled; Settle {} }

    // It comes and goes softly
    property bool here: false
    Component.onCompleted: here = true
    opacity: here ? 1 : 0
    scale: here ? 1 : 0.97
    Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
    function leave() { if (board.sheetFor === wid) board.sheetFor = ""; here = false; Sounds.play("remove"); gone.start() }
    Timer { id: gone; interval: Theme.durBase; onTriggered: slot.board.places.drop(slot.wid) }

    function rest() {
        held = false
        board.ghost.visible = false
        x = Qt.binding(() => col * step)
        y = Qt.binding(() => row * step)
        width = Qt.binding(() => w * step - Theme.space2)
        height = Qt.binding(() => h * step - Theme.space2)
        liveW = Qt.binding(() => w)
        liveH = Qt.binding(() => h)
    }
    function light(ex, ey, on) {
        if (on) { litX = ex; litY = ey; lit = true }
        else if (!held && litX === ex && litY === ey) lit = false
    }
    /// Pulls the edge or corner ex, ey by dx, dy from where the pull began, within the least and the
    /// greatest size and the grid; the other edges stay
    function pull(ex, ey, dx, dy) {
        const gap = Theme.space2, span = n => n * step - gap
        let l = start.x, t = start.y, r = start.x + start.w, b = start.y + start.h
        if (ex < 0) l = Math.max(0, r - span(maxW), Math.min(r - span(minW), l + dx))
        if (ex > 0) r = Math.min(span(board.columns), l + span(maxW), Math.max(l + span(minW), r + dx))
        if (ey < 0) t = Math.max(0, b - span(maxH), Math.min(b - span(minH), t + dy))
        if (ey > 0) b = Math.min(span(board.rows), t + span(maxH), Math.max(t + span(minH), b + dy))
        x = l
        y = t
        width = r - l
        height = b - t
        const cw = Math.max(minW, Math.min(maxW, Math.round((r - l + gap) / step)))
        const ch = Math.max(minH, Math.min(maxH, Math.round((b - t + gap) / step)))
        liveW = cw
        liveH = ch
        landing = [ex < 0 ? col + w - cw : col, ey < 0 ? row + h - ch : row, cw, ch]
        board.ghost.show(landing[0], landing[1], cw, ch, wid)
    }

    // With the keys, while the desktop is arranged: Tab goes from one to the next, the arrows move it,
    // with Shift they size it, Delete takes it off, Enter opens its options
    activeFocusOnTab: board.arranging
    Keys.onPressed: event => {
        if (!board.arranging) return
        const d = ({ [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] })[event.key]
        if (d && event.modifiers & Qt.ShiftModifier) board.places.put(wid, col, row, Math.max(minW, Math.min(maxW, w + d[0])), Math.max(minH, Math.min(maxH, h + d[1])))
        else if (d) board.places.put(wid, col + d[0], row + d[1], w, h)
        else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) leave()
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && sets) board.openSheet(wid)
        else return
        board.byKeys = true
        event.accepted = true
    }
    Accessible.role: Accessible.Grouping
    Accessible.name: kind ? kind.name : type

    Glass {
        anchors.fill: parent
        visible: loader.status === Loader.Ready
        board: slot.board
        radius: slot.corner
        at: Qt.point(slot.x, slot.y)
    }

    Loader {
        id: loader
        width: parent.width
        height: parent.height
        source: slot.source
        onLoaded: {
            item.arranging = Qt.binding(() => slot.board.arranging)
            if ("cols" in item) item.cols = Qt.binding(() => slot.liveW)
            if ("rows" in item) item.rows = Qt.binding(() => slot.liveH)
            if ("live" in item) item.live = Qt.binding(() => slot.board.live)
            slot.first = {}
            slot.apply()
        }
    }
    /// The options as they stand in the entry; one that was taken back takes what the file says
    property var first: ({})
    function apply() {
        const item = loader.item, props = extra.props || {}
        if (!item) return
        for (const k in first) if (!(k in props)) { item[k] = first[k]; delete first[k] }
        for (const k in props) {
            // One of the shell's own takes its options and nothing else; the file is written by hand too
            if (!(k in item) || !extra.source && !Kinds.takes(slot.type, k)) continue
            if (!(k in first)) first[k] = item[k]
            if (JSON.stringify(item[k]) === JSON.stringify(props[k])) continue
            // One that does not fit leaves the others alone
            try { item[k] = props[k] } catch (e) { console.info("widgets.json:", slot.type, "takes no", k); delete first[k] }
        }
    }
    onExtraChanged: apply()
    Connections {
        target: loader.item
        ignoreUnknownSignals: true
        function onKept(key, value) { slot.board.places.setOption(slot.wid, key, value) }
        function onSetup() { slot.board.openSheet(slot.wid) }
        function onTypingChanged() { slot.board.writing = loader.item.typing }
    }
    Connections {
        target: slot.board
        function onWritingChanged() { if (!slot.board.writing && loader.item && loader.item.typing) loader.item.typing = false }
        function onArrangingChanged() { if (loader.item && loader.item.typing) loader.item.typing = false }
    }
    // A kind that is not there any more leaves its place to be seen and taken off
    Surface {
        anchors.fill: parent
        visible: loader.status === Loader.Error || slot.source === ""
        Label {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space4 }
            wrapMode: Text.Wrap
            text: "“" + slot.type + "” is not on this PC. Arrange widgets takes it off."
            textStyle: "caption"
            color: Theme.textMuted
        }
    }

    // The keyboard stands on it
    Rectangle {
        anchors { fill: parent; margins: -3 }
        visible: slot.activeFocus && slot.board.arranging && slot.board.byKeys
        radius: slot.corner + 3
        color: "transparent"
        border.width: 2
        border.color: Theme.focus
    }

    HoverHandler { id: over }
    // While the desktop is arranged a press takes hold of it: the arrows then move it
    TapHandler { enabled: slot.board.arranging; onTapped: { slot.forceActiveFocus(); slot.board.touched(slot.wid) } }

    // A drag where nothing in the widget takes the press moves it; a control in it keeps its press
    DragHandler {
        id: drag
        target: slot
        cursorShape: Qt.ClosedHandCursor
        grabPermissions: PointerHandler.CanTakeOverFromHandlersOfDifferentType | PointerHandler.ApprovesTakeOverByAnything
        xAxis.minimum: 0
        xAxis.maximum: slot.board.columns * slot.step - Theme.space2 - slot.width
        yAxis.minimum: 0
        yAxis.maximum: slot.board.rows * slot.step - Theme.space2 - slot.height
        onActiveChanged: {
            if (active) { slot.held = true; slot.board.touched(slot.wid); return }
            slot.board.places.put(slot.wid, Math.round(slot.x / slot.step), Math.round(slot.y / slot.step), slot.w, slot.h)
            slot.rest()
        }
    }
    function track() { board.ghost.show(Math.round(x / step), Math.round(y / step), w, h, wid) }
    onXChanged: if (drag.active) track()
    onYChanged: if (drag.active) track()

    Edges { anchors.fill: parent; z: 2; slot: slot }
    Tools { z: 5; slot: slot; shown: slot.board.arranging && !slot.held && (over.hovered || slot.activeFocus || slot.board.sheetFor === slot.wid) }
}
