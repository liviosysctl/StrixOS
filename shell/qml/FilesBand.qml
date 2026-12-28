// The frame that is pulled over a list or tiles to choose what lies under it. It goes on over the edge: the list runs
// along for as long as the pointer is held there.
import QtQuick
import Strix

Item {
    id: root

    required property Flickable sheet
    required property int count
    property int columns: 1
    property real wide: 1
    property real tall: 1
    /// Between two cells
    property real gap: 0
    /// Something under the pointer is carried instead
    property bool blocked: false
    signal begun(bool more)
    signal swept(var picked)

    readonly property bool active: pull.active
    // Both in the space of what scrolls
    property point first
    property point last
    readonly property rect frame: Qt.rect(Math.min(first.x, last.x), Math.min(first.y, last.y), Math.abs(last.x - first.x), Math.abs(last.y - first.y))

    function there(p) { const at = root.mapToItem(sheet, p.x, p.y); return Qt.point(at.x, at.y + sheet.contentY) }
    function sweep() {
        last = there(pull.centroid.position)
        const f = frame, from = Math.max(0, Math.floor(f.y / tall)) * columns, to = Math.min(count, (Math.floor((f.y + f.height) / tall) + 1) * columns), picked = []
        for (let i = from; i < to; i++) {
            const x = i % columns * wide, y = Math.floor(i / columns) * tall
            if (f.x < x + wide - gap && f.x + f.width > x && f.y < y + tall - gap && f.y + f.height > y) picked.push(i)
        }
        swept(picked)
    }

    anchors.fill: parent
    DragHandler {
        id: pull
        target: null
        enabled: !root.blocked || active
        onActiveChanged: if (active) { root.begun((centroid.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0); root.first = root.there(centroid.pressPosition); root.sweep() }
        onCentroidChanged: if (active) root.sweep()
    }
    Timer {
        interval: 16
        repeat: true
        running: pull.active
        onTriggered: {
            const y = pull.centroid.position.y, edge = 28
            const by = y < edge ? (y - edge) / 3 : y > root.height - edge ? (y - root.height + edge) / 3 : 0
            if (by === 0) return
            const s = root.sheet, low = -s.topMargin, high = Math.max(low, s.contentHeight - s.height + s.bottomMargin)
            const to = Math.max(low, Math.min(high, s.contentY + by))
            if (to !== s.contentY) { s.contentY = to; root.sweep() }
        }
    }
    Item {
        anchors.fill: parent
        clip: true
        z: 1
        Rectangle {
            readonly property point at: root.sheet.mapToItem(root, root.frame.x, root.frame.y - root.sheet.contentY)
            visible: pull.active
            x: at.x; y: at.y; width: root.frame.width; height: root.frame.height
            radius: Math.min(Theme.radiusMd, width / 2, height / 2)
            color: Theme.chosen
            border { width: Theme.lineHair; color: Theme.accentText }
        }
    }
}
