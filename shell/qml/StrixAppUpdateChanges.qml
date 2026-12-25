// What a version brings, in the groups of the changelog: { added, changed, fixed, inside }, the
// sentences of packages/tools (news.rs). Each group shows its first lines and the rest on demand.
import QtQuick
import Strix
import "StrixAppUpdateWords.js" as Words

Column {
    id: root

    property var changes: null
    property int most: 6
    readonly property var groups: !changes ? [] : [
        { title: "New", lines: changes.added || [] },
        { title: "Changed", lines: changes.changed || [] },
        { title: "Fixed", lines: changes.fixed || [] }
    ].filter(g => g.lines.length > 0)
    readonly property int inside: changes ? changes.inside || 0 : 0

    width: parent ? parent.width : 0
    spacing: Theme.space5

    Repeater {
        model: root.groups
        StrixAppGroup {
            id: group
            required property var modelData
            property bool all: false
            title: modelData.title
            gap: Theme.space2
            Repeater {
                model: group.all ? group.modelData.lines : group.modelData.lines.slice(0, root.most)
                Label { required property string modelData; width: parent.width; wrapMode: Text.WordWrap; text: modelData }
            }
            Button {
                visible: !group.all && group.modelData.lines.length > root.most
                // Its words stand under those of the lines
                x: -leftPadding
                variant: "quiet"
                text: "Show " + (group.modelData.lines.length - root.most) + " more"
                onClicked: group.all = true
            }
        }
    }
    Label {
        visible: root.inside > 0
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "caption"
        color: Theme.textMuted
        text: (root.groups.length > 0 ? "And " : "") + Words.many(root.inside, "change") + " on the inside that you will not notice."
    }
}
