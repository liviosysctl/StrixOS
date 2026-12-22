// The pages of Settings in their groups, which a gap parts. The selection glides from page to page.
import QtQuick
import Strix

Item {
    id: root

    /// The names show; without them only the symbols
    property bool named: true
    /// The page that is open
    property string page
    signal chosen(string id)
    /// Where the row of the open page stands
    signal spot(real y, real height)

    readonly property real rowHeight: Theme.control
    readonly property var rows: {
        const out = []
        SettingsIndex.groups.forEach((group, g) => group.forEach(p => out.push({ page: p, gaps: g })))
        return out
    }
    readonly property int now: root.rows.findIndex(r => r.page.id === root.page)

    implicitHeight: root.rows.length * root.rowHeight + (SettingsIndex.groups.length - 1) * Theme.space3
    onNowChanged: if (now >= 0) root.spot(yOf(now), rowHeight)
    function yOf(i) { return i * root.rowHeight + root.rows[i].gaps * Theme.space3 }

    Glide {
        // count: the rows are made after this binding is first read
        target: made.count > root.now && root.now >= 0 ? made.itemAt(root.now) : null
        visible: !!target
    }
    Repeater {
        id: made
        model: root.rows
        ListRow {
            id: entry
            required property var modelData
            required property int index
            y: root.yOf(index)
            width: root.width
            height: root.rowHeight
            // Without a name the symbol stands in the middle
            leftPadding: root.named ? Theme.space2 : (width - Theme.icon) / 2
            text: root.named ? modelData.page.title : ""
            iconName: modelData.page.icon
            selected: index === root.now
            glide: true
            Accessible.name: modelData.page.title
            onClicked: root.chosen(modelData.page.id)
            // The arrows walk the pages wherever the focus is in the list
            focusPolicy: Qt.NoFocus
            ToolTip { text: entry.modelData.page.title; visible: !root.named && entry.hovered; x: entry.width + Theme.space2; y: (entry.height - height) / 2 }
        }
    }
}
