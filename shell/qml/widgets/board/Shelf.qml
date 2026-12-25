// The shelf of the desktop while it is arranged: every kind of widget there is, in groups and found
// by typing, each shown live. The chosen one stands at the right in the size it will have; it is put
// into the first free room with the button or Enter, or dragged onto the desktop, as any of the
// small ones can be. As soon as a widget on the desktop is touched the shelf folds to a line, to
// give the room back.
import QtQuick
import Strix
import qs.widgets
import qs.widgets.parts

FocusScope {
    id: root

    required property var board
    property bool shown: false

    property string group: ""
    property string words: ""
    property string size: ""
    readonly property var found: Kinds.find(group, words)
    readonly property var chosen: found.length ? found[Math.max(0, Math.min(found.length - 1, grid.currentIndex))] : null
    /// A size the chosen kind has: the picked one, or the one it comes in
    readonly property string sizeOf: chosen ? (chosen.sizes.includes(size) ? size : chosen.sizes[0]) : "small"
    readonly property var cells: Kinds.sizes[sizeOf]
    /// Being carried onto the desktop: the shelf steps aside
    readonly property bool carrying: board.carrier.type !== ""
    readonly property bool open: shown && board.unfolded && !carrying
    /// How often each kind stands on the board
    readonly property var standing: {
        board.places.told
        const out = {}
        for (const e of board.layout || []) out[e.type] = (out[e.type] || 0) + 1
        return out
    }
    readonly property bool fits: { board.places.told; board.columns; board.rows; return chosen !== null && board.places.room(cells.w, cells.h) !== null }

    /// Widgets of a larger screen that found no room on this one
    readonly property int waiting: board.places.waiting.length
    readonly property string lacking: waiting === 1 ? "One more has no room on this screen" : waiting + " more have no room on this screen"

    function put() { if (chosen && fits) board.places.place(chosen.id, cells.w, cells.h) }

    // Clear, not hidden, while it fades: glass that is hidden loses its picture before it is gone.
    // The board throws the shelf away when it is no longer needed
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
    onOpenChanged: if (open) search.field.forceActiveFocus()
    Component.onCompleted: if (open) search.field.forceActiveFocus()

    // ------------------------------------------------------------ unfolded
    Floating {
        id: panel
        board: root.board
        veil: 0.55
        readonly property real gap: Theme.space4
        width: Math.min(1240, parent.width)
        height: Math.min(488, parent.height)
        x: Math.round((parent.width - width) / 2)
        y: parent.height - height + (root.open ? 0 : Theme.space7)
        opacity: root.open ? 1 : 0
        // Not by way of `open`, which goes off as something is taken: for a moment nothing here would
        // answer, and the drag that has just begun would end
        enabled: root.shown && root.board.unfolded
        Behavior on y { NumberAnimation { duration: Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }

        // The groups
        Column {
            id: rail
            x: panel.gap
            y: panel.gap
            width: 172
            spacing: Theme.space3
            SearchField {
                id: search
                width: parent.width
                placeholderText: "Search widgets"
                onTextChanged: { root.words = text; grid.currentIndex = 0 }
                field.Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape && text !== "") text = ""
                    else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) grid.forceActiveFocus()
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.put()
                    else return
                    event.accepted = true
                }
            }
            Column {
                width: parent.width
                Repeater {
                    model: [{ id: "", name: "All", icon: "layout-grid" }].concat(Kinds.groups)
                    ListRow {
                        required property var modelData
                        width: rail.width
                        iconName: modelData.icon
                        text: modelData.name
                        selected: root.words.trim() === "" && root.group === modelData.id
                        onClicked: { search.text = ""; root.group = modelData.id; grid.currentIndex = 0; grid.positionViewAtBeginning() }
                    }
                }
            }
        }
        Column {
            anchors { left: rail.left; right: rail.right; bottom: parent.bottom; bottomMargin: panel.gap }
            spacing: Theme.space3
            Label {
                x: Theme.space2
                width: parent.width - x
                text: root.waiting > 0 ? root.lacking + "." : "Drag one onto the desktop, or choose it and press Add."
                textStyle: "caption"
                color: Theme.textMuted
                wrapMode: Text.Wrap
            }
            Button { width: parent.width; text: "Done"; onClicked: root.board.done() }
        }

        // The kinds
        GridView {
            id: grid
            anchors { left: rail.right; leftMargin: panel.gap; right: side.left; rightMargin: panel.gap; top: parent.top; topMargin: panel.gap; bottom: parent.bottom; bottomMargin: 1 }
            readonly property int across: Math.max(1, Math.floor(width / 128))
            cellWidth: Math.floor(width / across)
            cellHeight: 148
            clip: true
            cacheBuffer: 0
            acceptedButtons: Qt.NoButton
            boundsBehavior: Flickable.StopAtBounds
            bottomMargin: panel.gap
            keyNavigationEnabled: true
            activeFocusOnTab: true
            model: root.found
            Keys.onReturnPressed: root.put()
            Keys.onEnterPressed: root.put()
            Accessible.role: Accessible.List
            Accessible.name: "Widgets"

            delegate: Tile { shelf: root; view: grid }
        }
        // Nothing found
        Column {
            anchors.centerIn: grid
            visible: root.found.length === 0
            spacing: Theme.space1
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: "No widget is called that"; textStyle: "heading" }
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: "Try “time”, “music” or “disk”."; textStyle: "caption"; color: Theme.textMuted }
        }
        // More below
        Rectangle {
            anchors { left: grid.left; right: grid.right; bottom: grid.bottom }
            height: Theme.lineHair
            visible: !grid.atYEnd
            color: Theme.alpha(Theme.text, 0.17)
        }

        // The chosen one, as large as it will be
        Item {
            id: side
            anchors { right: parent.right; rightMargin: panel.gap; top: parent.top; topMargin: panel.gap; bottom: parent.bottom; bottomMargin: panel.gap }
            width: 4 * root.board.step - Theme.space2
            visible: root.chosen !== null
            Column {
                id: head
                width: parent.width
                Label { text: root.chosen ? root.chosen.name : ""; textStyle: "subtitle"; width: parent.width; elide: Text.ElideRight }
                Label { text: root.chosen ? root.chosen.text : ""; textStyle: "caption"; color: Theme.textMuted; width: parent.width; elide: Text.ElideRight }
            }
            Item {
                anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: Theme.space3; bottom: foot.top; bottomMargin: Theme.space3 }
                Preview {
                    id: large
                    anchors.fill: parent
                    type: root.chosen ? root.chosen.id : ""
                    w: root.cells.w
                    h: root.cells.h
                    live: root.open
                }
                HoverHandler { cursorShape: Qt.OpenHandCursor }
                Carry { shelf: root; kind: root.chosen ? root.chosen.id : ""; cells: root.cells }
            }
            Item {
                id: foot
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Theme.control
                Segmented {
                    id: sizes
                    visible: !!root.chosen && root.chosen.sizes.length > 1
                    readonly property var ids: root.chosen ? Kinds.all.filter(s => root.chosen.sizes.includes(s)) : []
                    model: ids.map(s => Kinds.sizes[s].name)
                    Binding on currentIndex { value: Math.max(0, sizes.ids.indexOf(root.sizeOf)); restoreMode: Binding.RestoreNone }
                    onActivated: index => root.size = ids[index]
                }
                Button {
                    anchors.right: parent.right
                    variant: "primary"
                    enabled: root.fits
                    text: root.fits ? "Add" : "No room"
                    onClicked: root.put()
                }
            }
        }
    }

    // ------------------------------------------------------------ folded: a line, as of the dock
    Floating {
        id: line
        board: root.board
        readonly property bool open: root.shown && !root.board.unfolded && !root.carrying && root.board.holding === 0
        inset: Theme.space1
        elevation: "pop"
        width: row.implicitWidth + 2 * inset
        height: Theme.control + 2 * inset
        x: Math.round((parent.width - width) / 2)
        y: parent.height - height + (open ? 0 : Theme.space4)
        opacity: open ? 1 : 0
        enabled: open
        Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        Row {
            id: row
            x: line.inset
            y: line.inset
            spacing: Theme.space1
            Button { iconName: "plus"; text: "Add widgets"; variant: "quiet"; onClicked: root.board.unfolded = true }
            Label {
                height: Theme.control
                leftPadding: Theme.space3
                rightPadding: Theme.space3
                text: root.waiting > 0 ? root.lacking : "Drag to move, pull an edge to size"
                color: Theme.textMuted
            }
            Button { variant: "primary"; text: "Done"; onClicked: root.board.done() }
        }
    }
}
