// The messages of a talk, one under the other, of which only those near the window are made: a talk of
// five hundred opens as fast as one of five. What is read stays where it is when something above it
// changes its height; at the end it follows what is being written until Livio scrolls up.
//   ChatRoll { pane: talk; column: 640 }
import QtQuick
import Strix
import ".."
import "ChatReading.js" as Reading

Item {
    id: root

    /// The talk it stands in (ChatTalk)
    required property var pane
    /// The width of what is read, how far it stands from the left, and whether there is a margin
    property real column: 640
    property real edge: 0
    property bool margin: true
    readonly property alias flick: flick
    /// It stands at the end and follows it
    property bool following: true
    readonly property bool atEnd: flick.contentY >= flick.contentHeight - flick.height - 2
    /// The rows that are made
    property int from: 0
    property int to: -1
    /// A row that stays made although it is out of sight: something is marked in it
    property int held: -1

    function made(i) { const s = seats.itemAt(i); return s ? s.item : null }
    function toEnd() { root.following = true; root.settle() }
    function toStart() { root.following = false; root.go(0) }
    /// Something in the text is about to be unfolded or folded: the line that was pressed stays where it is
    function stay() { root.following = false; root.staying = true }
    property bool staying: false
    function turn(pages) { root.scroll(pages * flick.height * 0.85) }
    function scroll(by) {
        const y = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + by))
        root.following = by > 0 && y >= flick.contentHeight - flick.height - 2
        root.go(y)
    }
    /// Brings row i into sight
    function reveal(i) {
        const s = seats.itemAt(i)
        if (!s) return
        root.following = false
        if (s.y < flick.contentY || s.y > flick.contentY + flick.height - 80) root.go(Math.max(0, Math.min(s.y - Theme.space5, flick.contentHeight - flick.height)))
    }

    /// Brings the lower end of row i into sight, when something came up under it
    function show(i) {
        const s = seats.itemAt(i)
        if (s && s.y + s.height > flick.contentY + flick.height) root.scroll(Math.min(s.y - flick.contentY, s.y + s.height - flick.contentY - flick.height + Theme.space3))
    }

    // ------------------------------------------------------------------ where it stands
    // The row at the upper edge and how much of it is above: what is held when heights change
    property int anchorRow: 0
    property real anchorAbove: 0
    /// It is moved by the code here, not by Livio
    property bool moving: false
    property real seen: 0
    /// How high it all was when it was last put somewhere: Qt moves it by itself when that shrinks
    property real tall: 0
    function go(y) {
        root.moving = true
        root.tall = flick.contentHeight
        flick.contentY = y
        root.moving = false
        root.look()
    }
    function settle() {
        if (root.following) root.go(Math.max(0, flick.contentHeight - flick.height))
        else {
            const s = seats.itemAt(root.anchorRow)
            if (s) root.go(Math.max(0, Math.min(s.y + root.anchorAbove, Math.max(0, flick.contentHeight - flick.height))))
            if (root.staying) { root.staying = false; root.following = root.atEnd }
        }
    }
    /// The row that stands at a height, found by halving
    function rowAt(y) {
        let a = 0, b = seats.count - 1
        while (a < b) { const m = (a + b + 1) >> 1, s = seats.itemAt(m); if (s && s.y <= y) a = m; else b = m - 1 }
        return Math.max(0, a)
    }
    function look() {
        const row = root.rowAt(flick.contentY), s = seats.itemAt(row)
        root.anchorRow = row
        root.anchorAbove = s ? flick.contentY - s.y : 0
        const from = root.rowAt(flick.contentY - flick.height * 0.7), to = root.rowAt(flick.contentY + flick.height * 1.7)
        // The far end moves first: between the two never more rows are made than there have to be
        if (from < root.from) { root.to = to; root.from = from }
        else { root.from = from; root.to = to }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: all.implicitHeight + Theme.space5
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        onHeightChanged: root.settle()
        onContentYChanged: {
            const up = contentY < root.seen
            root.seen = contentY
            if (root.moving) return
            if (root.tall !== flick.contentHeight) { Qt.callLater(root.settle); return }
            root.following = !up && root.atEnd
            root.look()
        }
        Column {
            id: all
            x: root.edge
            width: flick.width - x
            topPadding: Theme.space3
            onPositioningComplete: root.settle()
            Repeater {
                id: seats
                model: root.pane.session.turns
                Item {
                    id: seat
                    required property var message
                    required property int index
                    readonly property bool last: index === seats.count - 1
                    readonly property Item item: body.item
                    width: all.width
                    height: body.item ? body.item.implicitHeight : seat.message.tall > 0 ? seat.message.tall : Reading.guess(seat.message.text, root.column) + 60
                    onHeightChanged: if (body.item && seat.message) seat.message.tall = height
                    Loader {
                        id: body
                        active: seat.index >= root.from && seat.index <= root.to || seat.index === root.held || seat.last
                        width: seat.width
                        sourceComponent: ChatTurn { pane: root.pane; message: seat.message; index: seat.index; last: seat.last; column: root.column; margin: root.margin }
                    }
                }
            }
        }
    }
    FadeEdge { flick: flick }
    SettingsScroll { anchors.right: parent.right; anchors.rightMargin: 2; flick: flick; lit: flick.moving || over.hovered }
    HoverHandler { id: over }
}
