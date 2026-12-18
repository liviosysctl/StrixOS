// A page of Settings: its groups (SettingGroup) in two columns of nearly the same height, in their
// order, the first ones on the left; one column where the page is narrow (the welcome) or shows a
// single group, which then takes the whole width. Nothing on a page scrolls: a long list turns
// pages in its own group (Pager).
// The page holds its services (Process, FileView and the like) beside its groups.
// The groups stay children of the page and are only moved: taking them out and back in (into
// columns) left a group that showed again later undrawn.
import QtQuick
import Strix

Item {
    id: root

    /// The gap between two groups
    property real spacing: Theme.space3
    default property alias content: root.data
    /// Two columns where the page is wide and has more than one group to show
    readonly property int columns: width >= 720 && shown > 1 ? 2 : 1
    /// The groups that show
    property int shown: 0
    /// The groups, in their order
    property var groups: []
    readonly property real columnWidth: root.columns === 2 ? (root.width - root.spacing) / 2 : root.width

    implicitHeight: 0

    /// Sets the groups in their columns, split where the two come out nearest in height
    function place() {
        const showing = root.groups.filter(g => g.visible)
        root.shown = showing.length
        const h = showing.map(g => g.height + root.spacing)
        let split = showing.length
        if (root.columns === 2) {
            const total = h.reduce((a, b) => a + b, 0)
            let best = Infinity
            let above = 0
            for (let i = 0; i <= showing.length; i++) {
                const worse = Math.max(above, total - above)
                // On a tie the left column takes more: a page never starts in its right half
                if (worse < best || (worse === best && above >= total - above)) { best = worse; split = i }
                if (i < showing.length) above += h[i]
            }
        }
        let left = 0
        let right = 0
        showing.forEach((g, i) => {
            g.width = root.columnWidth
            if (i < split) { g.x = 0; g.y = left; left += h[i] }
            else { g.x = root.columnWidth + root.spacing; g.y = right; right += h[i] }
        })
        root.implicitHeight = Math.max(0, Math.max(left, right) - root.spacing)
    }
    Timer { id: later; interval: 0; onTriggered: root.place() }
    onColumnsChanged: later.restart()
    onWidthChanged: later.restart()
    Component.onCompleted: {
        const found = []
        for (const c of root.children) found.push(c)
        for (const g of found) {
            g.heightChanged.connect(later.restart)
            g.visibleChanged.connect(later.restart)
        }
        root.groups = found
        root.place()
    }
}
