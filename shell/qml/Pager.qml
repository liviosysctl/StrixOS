// The pages of a long list in a group of Settings, which does not scroll: "11-20 of 34" between
// two arrows, at the right of the group's title. `count` things, `per` on a page; the list shows
// model.slice(pager.from, pager.to). It hides while everything fits on one page.
//   SettingGroup { title: "Versions"; aside: Pager { id: pager; count: list.length; per: 8 } }
import QtQuick
import Strix

Row {
    id: root

    property int count: 0
    property int per: 10
    property int at: 0
    readonly property int pages: Math.max(1, Math.ceil(count / per))
    readonly property int from: Math.min(at, pages - 1) * per
    readonly property int to: from + per

    visible: count > per
    spacing: Theme.space1

    IconButton { iconName: "chevron-left"; enabled: root.at > 0; onClicked: root.at = Math.min(root.at, root.pages - 1) - 1 }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        textStyle: "caption"
        color: Theme.textMuted
        text: (root.from + 1) + "–" + Math.min(root.to, root.count) + " of " + root.count
    }
    IconButton { iconName: "chevron-right"; enabled: root.at < root.pages - 1; onClicked: root.at = Math.min(root.at, root.pages - 1) + 1 }
}
