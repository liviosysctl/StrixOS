// The grid the widgets of one screen stand on, in the manner of WidgetGrid of the design system,
// with a shelf that shows every kind there is, options for each widget and the keys. It divides its
// room into cells of grid-cell with a gap of space-2; a widget covers whole cells and stands on no
// other. `layout` is plain data, a list of entries with id, type, col, row, w, h, props and, for a
// widget from outside, source. Every change is told
// with changed(layout) and the owner keeps it; the board writes no file.
// Widgets are moved and sized at any time. Arranging opens the shelf (Shelf), out of which kinds are
// dragged or put, and shows the tools of each widget; Escape closes the options, then the shelf's
// search, then ends it.
import QtQuick
import QtQuick.Shapes
import Strix
import qs.widgets
import qs.widgets.parts

FocusScope {
    id: root

    property var layout: []
    property bool arranging: false
    /// The shelf opens on this board: only one of several screens shows it
    property bool shelfHere: true
    /// Somebody can see the widgets
    property bool live: true
    /// The picture behind the board and the item it fills, for the frosted glass
    property url backdrop
    property Item backdropArea: null
    signal changed(var layout)
    /// The person is done arranging
    signal done()

    readonly property int step: Theme.gridCell + Theme.space2
    readonly property int columns: Math.max(1, Math.floor((width + Theme.space2) / step))
    readonly property int rows: Math.max(1, Math.floor((height + Theme.space2) / step))
    /// The window has its size: before that nothing can be placed
    readonly property bool ready: width > step * 2 && height > step * 2
    /// Widgets glide to their place only after they stood once
    property bool settled: false
    /// How much darker the glass is under a widget than the design system has it
    readonly property real veil: 0.34

    /// Widgets being moved or pulled right now
    property int holding: 0
    /// The widget whose options are open, or ""
    property string sheetFor: ""
    /// The shelf is unfolded; it folds to its line when a widget is touched, to give the room back
    property bool unfolded: true
    /// Something on a widget is being typed into (a note, a new to-do)
    property bool writing: false
    /// The keys are in use: only then the ring of the focus shows
    property bool byKeys: false
    readonly property alias ghost: ghost
    readonly property alias carrier: carrier

    /// Which widget stands where: moving, adding and taking off go through it
    readonly property alias places: places
    Places {
        id: places
        columns: root.columns
        rows: root.rows
        ready: root.ready
        layout: root.layout
        onChanged: layout => root.changed(layout)
        onLoaded: settle.restart()
    }
    Timer { id: settle; interval: 100; onTriggered: root.settled = true }
    onArrangingChanged: {
        unfolded = true
        if (!arranging) { sheetFor = ""; byKeys = false; fading.restart() }
    }
    // The shelf fades before it is thrown away
    Timer { id: fading; interval: Theme.durSlow }

    function item(id) {
        for (let i = 0; i < slots.count; i++) { const s = slots.itemAt(i); if (s && s.wid === id) return s }
        return null
    }
    // The keys go back to the widget whose options were open
    property string sheetWas: ""
    onSheetForChanged: {
        const back = sheetFor === "" && arranging ? item(sheetWas) : null
        // After the shelf, which asks for them at the same moment
        if (back) Qt.callLater(() => { if (sheetFor === "" && arranging) back.forceActiveFocus() })
        sheetWas = sheetFor
    }
    function openSheet(id) { unfolded = false; sheetFor = id }
    /// A widget was taken hold of: the shelf makes room
    function touched(id) { if (arranging) unfolded = false; if (sheetFor !== id) sheetFor = "" }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab || event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_Up || event.key === Qt.Key_Down) byKeys = true
        if (event.key !== Qt.Key_Escape) return
        event.accepted = true
        if (sheetFor !== "") sheetFor = ""
        else if (arranging) done()
    }

    // A press on the bare desktop ends what was typed into a widget and closes the options
    // look: pointer because it is the bare desktop, and Escape does the same
    TapHandler {
        enabled: root.writing || root.sheetFor !== ""
        onTapped: event => {
            const there = root.places.on(Math.floor(event.position.x / root.step), Math.floor(event.position.y / root.step), 1, 1, "")
            root.writing = false
            if (!there || there.length === 0) root.sheetFor = ""
        }
    }

    // The corners of the cells, while the desktop is arranged or a widget is moved or pulled
    Item {
        id: dots
        anchors.fill: parent
        opacity: root.arranging || root.holding > 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        // Small crosses with a dark edge: they stand on the lines of any print
        readonly property string marks: {
            if (!visible) return ""
            let path = ""
            for (let c = 0; c <= root.columns; c++) for (let r = 0; r <= root.rows; r++) {
                const x = c * root.step - Theme.space2 / 2 + 0.5, y = r * root.step - Theme.space2 / 2 + 0.5
                path += "M" + (x - 3) + " " + y + "H" + (x + 3) + "M" + x + " " + (y - 3) + "V" + (y + 3)
            }
            return path
        }
        Shape {
            anchors.fill: parent
            ShapePath { strokeColor: Theme.alpha(Theme.background, 0.7); strokeWidth: 3; fillColor: "transparent"; PathSvg { path: dots.marks } }
            ShapePath { strokeColor: Theme.alpha(Theme.text, 0.8); strokeWidth: 1; fillColor: "transparent"; PathSvg { path: dots.marks } }
        }
    }

    // Where a moved, pulled or carried widget would land, in the accent where it may
    Rectangle {
        id: ghost
        property bool fits: false
        visible: false
        radius: Theme.radiusLg
        color: Theme.alpha(fits ? Theme.accent : Theme.error, 0.1)
        border.width: Theme.lineHair
        border.color: Theme.alpha(fits ? Theme.accent : Theme.error, 0.8)
        function show(col, row, w, h, id) {
            x = col * root.step
            y = row * root.step
            width = w * root.step - Theme.space2
            height = h * root.step - Theme.space2
            fits = places.free(col, row, w, h, id) || places.other(id, col, row, w, h) !== ""
            visible = true
        }
    }

    Repeater {
        id: slots
        model: places.cells
        Slot { board: root }
    }

    // ------------------------------------------------------------ the shelf and the options
    Loader {
        id: shelf
        anchors.fill: parent
        z: 10
        active: root.arranging && root.shelfHere || fading.running
        focus: root.sheetFor === ""
        sourceComponent: Shelf { board: root; shown: root.arranging && root.shelfHere }
    }
    Loader {
        id: sheet
        z: 11
        active: root.sheetFor !== ""
        focus: root.sheetFor !== ""
        sourceComponent: Sheet { board: root; wid: root.sheetFor }
    }

    // A kind on its way from the shelf to the desktop: as it will stand there, under the pointer
    Item {
        id: carrier
        z: 12
        property string type: ""
        property int w: 4
        property int h: 2
        visible: type !== ""
        width: w * root.step - Theme.space2
        height: h * root.step - Theme.space2
        opacity: 0.94
        readonly property int col: Math.round(x / root.step)
        readonly property int row: Math.round(y / root.step)
        function take(kind, w, h, at) { carrier.w = w; carrier.h = h; carrier.type = kind; move(at) }
        /// Its middle follows the pointer, within the board
        function move(at) {
            x = Math.max(0, Math.min(root.columns * root.step - Theme.space2 - width, at.x - width / 2))
            y = Math.max(0, Math.min(root.rows * root.step - Theme.space2 - height, at.y - height / 2))
            ghost.show(col, row, w, h, "")
        }
        function release(keep) {
            const kind = type
            type = ""
            ghost.visible = false
            return keep ? places.place(kind, w, h, col, row) : ""
        }
        Rectangle { anchors.fill: parent; radius: Theme.radiusLg; color: Theme.alpha(Theme.background, 0.6) }
        Preview { anchors.fill: parent; type: carrier.type; w: carrier.w; h: carrier.h }
    }
}
