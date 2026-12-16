// A page of Settings: its groups (SettingGroup) in two columns of nearly the same height, in their
// order, the first ones on the left; one column where the page is narrow (the welcome). Nothing on
// a page scrolls: a long list turns pages in its own group (Pager).
// The page holds its services (Process, FileView and the like) beside its groups.
import QtQuick
import Strix

Item {
    id: root

    /// The gap between two groups
    property real spacing: Theme.space3
    default property alias content: pool.data
    readonly property int columns: width >= 720 ? 2 : 1
    /// The groups, in their order
    property var groups: []

    implicitHeight: Math.max(left.implicitHeight, right.implicitHeight)

    // Where the groups are made, before they are set in their columns
    Item { id: pool; visible: false; width: left.width }
    Column {
        id: left
        width: root.columns === 2 ? (root.width - root.spacing) / 2 : root.width
        spacing: root.spacing
    }
    Column {
        id: right
        x: left.width + root.spacing
        width: left.width
        spacing: root.spacing
        visible: root.columns === 2
    }

    /// Splits the groups where the two columns come out nearest in height, keeping their order
    function place() {
        const h = root.groups.map(g => g.visible ? g.height + root.spacing : 0)
        let split = root.groups.length
        if (root.columns === 2) {
            const total = h.reduce((a, b) => a + b, 0)
            let best = Infinity
            let above = 0
            for (let i = 0; i <= root.groups.length; i++) {
                const worse = Math.max(above, total - above)
                if (worse < best) { best = worse; split = i }
                if (i < root.groups.length) above += h[i]
            }
        }
        const wanted = root.groups.map((g, i) => i < split ? left : right)
        if (root.groups.every((g, i) => g.parent === wanted[i])) return
        // Again in their order: a group that moves comes first or last in its column
        root.groups.forEach(g => g.parent = pool)
        root.groups.forEach((g, i) => g.parent = wanted[i])
    }
    Timer { id: later; interval: 0; onTriggered: root.place() }
    onColumnsChanged: later.restart()
    Component.onCompleted: {
        const found = []
        for (const c of pool.children) found.push(c)
        for (const g of found) {
            g.heightChanged.connect(later.restart)
            g.visibleChanged.connect(later.restart)
        }
        root.groups = found
        root.place()
    }
}
