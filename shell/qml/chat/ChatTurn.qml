// One message of a talk: Livio's words, or an answer, and in the margin beside it the notes to the
// passages that are marked in it.
import QtQuick
import Strix

Item {
    id: root

    required property var pane
    /// ChatMessage
    required property var message
    required property int index
    property bool last: false
    /// The width of what is read
    property real column: 640
    property bool margin: true

    /// The remarks to this message, in the order they were made
    property var marks: []
    function gather() {
        const out = [], all = root.pane.session.remarks
        for (let i = 0; i < all.count; i++) { const r = all.get(i); if (r.message === root.message.number && r.message > 0) out.push({ key: r.key, quote: r.quote, nth: r.nth }) }
        if (JSON.stringify(out) !== JSON.stringify(root.marks)) root.marks = out
    }
    Component.onCompleted: root.gather()
    Connections { target: root.pane.session.remarks; function onCountChanged() { root.gather() } }

    /// The words of an answer, for the keys; and Livio's own are changed
    readonly property Item text: body.item && !root.message.mine ? body.item.text : null
    function change() { if (root.message.mine && body.item) body.item.change() }
    implicitHeight: body.implicitHeight + (root.last ? 0 : Theme.space6)

    Loader {
        id: body
        width: root.column
        sourceComponent: root.message.mine ? mine : answer
    }
    Component { id: mine; ChatMine { pane: root.pane; message: root.message } }
    Component { id: answer; ChatAnswer { pane: root.pane; message: root.message; index: root.index; last: root.last; marks: root.marks; onPlaced: notes.lay() } }

    // ------------------------------------------------------------------ the margin
    Item {
        id: notes
        visible: root.margin && root.marks.length > 0
        x: root.column + Theme.space5
        width: Math.min(300, root.width - x - Theme.space4)
        // One note under the other, each beside its passage or as near as there is room
        function lay() {
            if (!notes.visible || !body.item) return
            let free = 0
            const rows = []
            for (let i = 0; i < beside.count; i++) { const n = beside.itemAt(i); if (n && n.mark) rows.push({ note: n, at: body.item.spot(n.mark.quote, n.mark.nth) || Qt.point(root.column, 0) }) }
            rows.sort((a, b) => a.at.y - b.at.y)
            for (const r of rows) {
                r.note.at = r.at.y
                r.note.reach = Math.max(Theme.space4, notes.x - Theme.space2 - r.at.x - Theme.space2)
                r.note.y = Math.max(free, r.at.y)
                free = r.note.y + r.note.height + Theme.space3
            }
        }
        onVisibleChanged: lay()
        Repeater {
            id: beside
            model: root.margin ? root.pane.session.remarks : null
            Loader {
                id: seat
                required property int key
                required property int message
                required property string note
                readonly property var mark: root.marks.find(m => m.key === seat.key) || null
                readonly property real height0: item ? item.implicitHeight : 0
                property real at: 0
                property real reach: Theme.space4
                active: seat.message === root.message.number && seat.message > 0
                width: notes.width
                height: seat.height0
                onHeightChanged: notes.lay()
                onMarkChanged: notes.lay()
                sourceComponent: ChatRemark {
                    session: root.pane.session
                    key: seat.key
                    note: seat.note
                    at: seat.at - seat.y
                    reach: seat.reach
                    writing: root.pane.writing === seat.key
                    onDone: root.pane.toField()
                    onTaken: root.pane.writing = -1
                }
            }
        }
    }
}
