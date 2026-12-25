// An answer becomes a to-do, an event or a note: a short form under it, filled from the answer, to be
// looked over before it is kept.
import QtQuick
import Strix
import ".."
import "../ApDue.js" as Due
import "ChatLists.js" as Lists

Column {
    id: root

    required property var pane
    /// "todo", "event" or "note"
    required property string kind
    required property string source
    property bool busy: false
    readonly property string day: Lists.dated(when.text, new Date())
    readonly property var hours: from.text.match(/^(\d{1,2})[:.](\d\d)$/)
    readonly property bool good: title.text.trim() !== "" && (root.kind === "note" || root.kind === "todo" && (when.text.trim() === "" || root.day !== "") || root.kind === "event" && root.day !== "" && root.hours !== null)

    width: parent ? parent.width : 0
    spacing: Theme.space2
    Component.onCompleted: { title.text = Lists.gist(root.source); title.field.forceActiveFocus(); title.field.selectAll() }

    function keep() {
        if (!root.good || root.busy) return
        const item = { kind: root.kind, title: title.text.trim(), body: root.source }
        if (root.kind === "todo" && root.day !== "") item.due = Due.endOf(new Date(root.day + "T00:00")).toISOString()
        if (root.kind === "event") {
            const at = new Date(root.day + "T00:00")
            at.setHours(+root.hours[1], +root.hours[2])
            item.starts_at = at.toISOString()
            item.ends_at = new Date(at.getTime() + 3600000).toISOString()
        }
        root.busy = true
        root.pane.app.store.link.ask("item_create", item, () => {
            Sounds.play("add")
            root.pane.app.store.tell({ todo: "The to-do is in Strix.", event: "The event is in the calendar.", note: "The note is in Strix." }[root.kind])
            root.leave()
        }, why => { root.busy = false; title.error = why })
    }
    function leave() { root.pane.making = null; root.pane.toField() }
    Keys.onEscapePressed: root.leave()

    TextField { id: title; width: Math.min(parent.width, 520); onAccepted: root.keep(); field.Accessible.name: "Title" }
    Row {
        visible: root.kind !== "note"
        spacing: Theme.space2
        TextField { id: when; width: 150; placeholderText: root.kind === "todo" ? "Due: fri, 24.12." : "Day: fri, 24.12."; onAccepted: root.keep() }
        TextField { id: from; visible: root.kind === "event"; width: 104; placeholderText: "Hour: 18:00"; onAccepted: root.keep() }
        Label { height: Theme.control; color: Theme.textMuted; text: when.text !== "" && root.day !== "" ? Qt.formatDate(new Date(root.day + "T00:00"), "dddd, d MMMM") : "" }
    }
    Row {
        spacing: Theme.space1
        Button { text: ({ todo: "Make the to-do", event: "Make the event", note: "Keep the note" })[root.kind]; enabled: root.good && !root.busy; loading: root.busy; onClicked: root.keep() }
        Button { variant: "quiet"; text: "Leave it"; onClicked: root.leave() }
    }
}
