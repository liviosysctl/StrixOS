// What one of the staff costs: today with its limit, and the last thirty days as bars. The one under
// the pointer says its day.
import QtQuick
import Strix
import "ChatLists.js" as Lists

Item {
    id: root

    required property var app
    required property string who
    ChatCall { id: line; store: root.app.store }
    readonly property var one: root.app.store.one(root.who)
    /// [{ day, cost }], oldest first
    property var days: null
    property string trouble: ""
    readonly property real most: Math.max(0.01, ...(root.days || []).map(d => d.cost))
    readonly property real sum: (root.days || []).reduce((s, d) => s + d.cost, 0)
    property int at: -1
    readonly property var pointed: root.days ? root.days[root.at] || null : null

    onWhoChanged: root.load()
    Component.onCompleted: root.load()
    function load() {
        const who = root.who
        root.trouble = ""
        line.ask("staff_one", { id: who }, r => { if (root.who === who) root.days = r.days || [] }, why => root.trouble = why)
    }

    ChatWait { anchors.fill: parent; visible: root.days === null; trouble: root.trouble; text: "It is being read"; onAgain: root.load() }
    Column {
        visible: root.days !== null
        width: parent.width
        spacing: Theme.space4
        Column {
            width: parent.width
            spacing: Theme.space1
            Row {
                spacing: Theme.space2
                Label { id: sum; textStyle: "title"; text: Lists.francs(root.one.cost) }
                Label { anchors.baseline: sum.baseline; color: Theme.textMuted; text: "today" + (root.one.limit > 0 ? ", it pauses at " + Lists.francs(root.one.limit) : "") }
            }
        }
        ChatPause { visible: root.one.state === "paused"; width: parent.width; one: root.one; onGoOn: root.app.store.link.ask("staff_continue", { id: root.who }, null, root.app.store.complain) }
        Item {
            width: parent.width
            height: 96
            Row {
                id: bars
                anchors.fill: parent
                spacing: 2
                Repeater {
                    model: root.days || []
                    Item {
                        id: bar
                        required property var modelData
                        required property int index
                        width: (bars.width - 29 * bars.spacing) / Math.max(30, (root.days || []).length)
                        height: bars.height
                        HoverHandler { onHoveredChanged: if (hovered) root.at = bar.index; else if (root.at === bar.index) root.at = -1 }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: bar.modelData.cost > 0 ? Math.max(2, parent.height * bar.modelData.cost / root.most) : 1; topLeftRadius: 2; topRightRadius: 2; color: root.at === bar.index ? Theme.text : bar.modelData.cost > 0 ? Theme.textFaint : Theme.border }
                    }
                }
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.borderStrong }
        }
        Label { width: parent.width; elide: Text.ElideRight; color: Theme.textMuted; text: root.pointed ? Lists.francs(root.pointed.cost) + " on " + Lists.dayed(root.pointed.day) : Lists.francs(root.sum) + " in the last 30 days" }
    }
}
