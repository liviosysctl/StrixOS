// New names, for one thing or for many at once. For many: words are taken out and put in, and a # counts. What comes of
// it is seen before it is done.
pragma ComponentBehavior: Bound

import QtQuick
import Strix
import "FilesWords.js" as Words

Dialog {
    id: root

    property var things: []
    readonly property bool many: things.length > 1
    /// { path, to }
    readonly property var plan: things.map((e, i) => {
        const end = !e.folder && Words.ending(e.name) !== "" ? "." + Words.ending(e.name) : "", stem = e.name.slice(0, e.name.length - end.length)
        if (!many) return { path: e.path, was: e.name, to: name.text.trim() }
        let now = whole.text.trim() !== "" ? whole.text.trim().replace(/#+/, m => String(i + 1).padStart(Math.max(m.length, String(things.length).length), "0")) : stem
        if (out.text !== "") now = now.split(out.text).join(into.text)
        return { path: e.path, was: e.name, to: now + end }
    })
    readonly property bool clean: plan.every(p => p.to !== "" && p.to !== "." && p.to !== ".." && !p.to.includes("/")) && Object.keys(Words.among(plan.map(p => Words.folderOf(p.path) + "/" + p.to))).length === plan.length
    signal renamed(var plan)

    function ask(things) {
        root.things = things
        name.text = many ? "" : things[0].name
        whole.text = ""; out.text = ""; into.text = ""
        open()
    }
    // Once it stands and has the keyboard, else the choice of the letters is lost again
    onOpened: {
        const field = many ? whole.field : name.field
        field.forceActiveFocus(Qt.OtherFocusReason)
        // The ending stays, as one seldom means that
        if (!many) field.select(0, things[0].folder || Words.ending(things[0].name) === "" ? name.text.length : name.text.length - Words.ending(things[0].name).length - 1)
    }
    function done() { if (clean) { accept(); renamed(plan.filter(p => p.to !== p.was)) } }

    width: many ? 620 : 460
    height: contentItem.implicitHeight + topPadding + bottomPadding

    contentItem: Column {
        spacing: Theme.space3
        Label { width: parent.width; text: root.many ? "Rename " + root.things.length + " things" : "Rename"; textStyle: "title" }
        Label { visible: root.many; width: parent.width; text: "Leave the first field empty to keep the names and only exchange words in them."; color: Theme.textMuted; wrapMode: Text.WordWrap }
        TextField { id: name; field.Accessible.name: "New name"; visible: !root.many; width: parent.width; error: root.many || root.clean ? "" : "A name needs letters and cannot have a / in it"; onAccepted: root.done() }
        TextField { id: whole; visible: root.many; width: parent.width; label: "New name, # counts"; placeholderText: "Holiday ##"; onAccepted: root.done() }
        Row {
            visible: root.many
            width: parent.width
            spacing: Theme.space3
            TextField { id: out; width: (parent.width - Theme.space3) / 2; label: "Take out"; onAccepted: root.done() }
            TextField { id: into; width: (parent.width - Theme.space3) / 2; label: "Put in"; onAccepted: root.done() }
        }
        Column {
            visible: root.many
            width: parent.width
            Repeater {
                model: root.many ? root.plan.slice(0, 5) : []
                Item {
                    required property var modelData
                    width: parent.width; height: 28
                    Label { width: parent.width / 2 - 16; text: parent.modelData.was; color: Theme.textMuted; elide: Text.ElideMiddle; anchors.verticalCenter: parent.verticalCenter }
                    Icon { x: parent.width / 2 - 9; name: "arrow-right"; size: 15; anchors.verticalCenter: parent.verticalCenter }
                    Label { x: parent.width / 2 + 16; width: parent.width / 2 - 16; text: parent.modelData.to; elide: Text.ElideMiddle; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            Label { visible: root.plan.length > 5; text: "and " + (root.plan.length - 5) + " more"; textStyle: "caption"; color: Theme.textMuted }
            Label { visible: !root.clean; text: "Two of them would have the same name, or one has none."; textStyle: "caption"; color: Theme.error }
        }
        Row {
            anchors.right: parent.right
            spacing: Theme.space2
            Button { text: "Cancel"; variant: "quiet"; onClicked: root.reject() }
            Button { text: "Rename"; variant: "primary"; enabled: root.clean; onClicked: root.done() }
        }
    }
}
