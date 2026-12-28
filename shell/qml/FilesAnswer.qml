// The lower edge of the window while another program waits for a file: the name to save under, which kinds are shown, what
// the program wants to know besides, and the two ways out.
pragma ComponentBehavior: Bound

import QtQuick
import Strix
import "FilesWords.js" as Words

Item {
    id: root

    required property var store
    /// What the program asked for, as the service of the portal writes it down
    required property var request
    property var pane: null
    property int filter: request.filter ?? 0
    property var choices: (request.choices ?? []).reduce((all, c) => Object.assign(all, { [c.id]: c.value }), {})
    readonly property bool saves: request.kind === "save"
    readonly property alias name: name.text
    signal asked(var question)
    signal answered(var answer)
    signal cancelled()

    /// The endings that belong to each filter, null where every file fits
    property var globs: (request.filters ?? []).map(f => f.mimes.length > 0 ? null : f.globs)
    Component.onCompleted: (request.filters ?? []).forEach((f, i) => { if (f.mimes.length > 0) store.ask({ do: "globs", mimes: f.mimes }, got => { if (got) { const all = globs.slice(); all[i] = got.concat(f.globs); globs = all } }) })
    readonly property var shapes: { const of = globs[filter]; return of?.length > 0 ? of.map(g => new RegExp("^" + g.replace(/[.+^${}()|\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$", "i")) : null }
    function fits(e) { return e.folder || !["folder", "saves"].includes(request.kind) && (shapes === null || shapes.some(s => s.test(e.name))) }

    readonly property var picked: (pane?.things ?? []).filter(e => request.kind === "folder" ? e.folder : !e.folder)
    readonly property bool can: !!pane && !pane.bin && (saves ? name.text.trim() !== "" && !name.text.includes("/") : request.kind === "open" ? picked.length > 0 || pane.things.length === 1 : true)
    function end(paths) { answered({ paths: paths, filter: (request.filters ?? []).length > 0 ? filter : null, choices: choices }) }
    function take() {
        if (!can) return
        if (saves) {
            const path = Words.join(pane.path, name.text.trim())
            store.ask({ do: "entries", paths: [path] }, got => {
                if (got.length === 0) return end([path])
                if (got[0].folder) return pane.go(path)
                asked({ title: "Replace " + Words.brief(Words.nameOf(path)) + "?", text: "It is there already (" + Words.when(got[0].time) + "). The program writes over it.", ways: [{ text: "Replace", look: "danger", then: () => end([path]) }] })
            })
        } else if (request.kind === "open") { if (picked.length > 0) end(picked.map(e => e.path)); else pane.go(pane.things[0].path) }
        else end(request.kind === "folder" && picked.length > 0 ? picked.map(e => e.path) : [pane.path])
    }
    // A file that is pressed lends its name
    Connections { target: root.pane; function onChosenChanged() { if (root.saves && root.picked.length === 1) name.text = root.picked[0].name } }
    function write() { name.field.forceActiveFocus(Qt.OtherFocusReason); name.field.select(0, Words.ending(name.text) === "" ? name.text.length : name.text.length - Words.ending(name.text).length - 1) }

    // As in the folder above it: from the name, the lists and the buttons too. What is open in front takes the key first
    Keys.onEscapePressed: cancelled()

    height: rows.height + 2 * Theme.space3
    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
    Column {
        id: rows
        x: Theme.space5; y: Theme.space3
        width: parent.width - 2 * x
        spacing: Theme.space3
        Flow {
            visible: (root.request.choices ?? []).length > 0
            width: parent.width
            spacing: Theme.space4
            Repeater {
                model: root.request.choices ?? []
                Loader {
                    id: choice
                    required property var modelData
                    readonly property var options: modelData.options ?? []
                    sourceComponent: options.length === 0 ? tick : pick
                    Component { id: tick; CheckBox { height: Theme.control; text: choice.modelData.label; checked: root.choices[choice.modelData.id] === "true"; onToggled: root.choices = Object.assign({}, root.choices, { [choice.modelData.id]: String(checked) }) } }
                    Component {
                        id: pick
                        Row {
                            spacing: Theme.space2
                            Label { anchors.verticalCenter: parent.verticalCenter; text: choice.modelData.label; color: Theme.textMuted }
                            Select { searchable: false; model: choice.options.map(o => o[1]); currentIndex: Math.max(0, choice.options.findIndex(o => o[0] === root.choices[choice.modelData.id])); onActivated: i => root.choices = Object.assign({}, root.choices, { [choice.modelData.id]: choice.options[i][0] }) }
                        }
                    }
                }
            }
        }
        Item {
            width: parent.width
            height: Theme.control
            TextField { id: name; visible: root.saves; width: ends.x - Theme.space4; text: root.request.name ?? ""; placeholderText: "Name"; onAccepted: root.take() }
            Label {
                visible: !root.saves
                width: ends.x - Theme.space4
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideMiddle
                color: root.picked.length > 0 ? Theme.text : Theme.textMuted
                text: root.request.kind === "saves" ? Words.things(root.request.names.length) + " will be saved in here" : root.picked.length === 1 ? root.picked[0].name : root.picked.length > 1 ? Words.things(root.picked.length) : root.request.kind === "folder" ? "This folder, " + root.store.called(root.pane?.path ?? "") : root.request.title || (root.request.many ? "Choose one or more, with Ctrl or a frame" : "Choose a file")
            }
            Row {
                id: ends
                anchors.right: parent.right
                spacing: Theme.space2
                Select { visible: (root.request.filters ?? []).length > 1; searchable: false; model: (root.request.filters ?? []).map(f => f.name); currentIndex: root.filter; onActivated: i => root.filter = i }
                Button { text: "Cancel"; variant: "quiet"; onClicked: root.cancelled() }
                Button { text: (root.request.accept || (root.saves || root.request.kind === "saves" ? "Save" : root.request.kind === "folder" ? "Choose" : "Open")).replace(/_/g, ""); variant: "primary"; enabled: root.can; onClicked: root.take() }
            }
        }
    }
}
