// One question in the middle of the window, with the answers it can have and, where it needs them, fields to fill in or
// one of a few to choose:
//   question.ask({ title, text, fields: [{ label, value, hint, secret }], kinds: ["zip", "7z"], ways: [{ text, look, then: (values, kind) => … }] })
// Return takes the last way, unless that destroys something: then the keyboard stands on Cancel.
pragma ComponentBehavior: Bound

import QtQuick
import Strix

Dialog {
    id: root

    property var of: ({ title: "", text: "", ways: [] })
    property var values: []
    property int kind: 0
    /// What is asked once this one has gone. Opened again before it is quite closed, it would not hear the keyboard
    property var later: []

    onClosed: Qt.callLater(next)
    function next() { if (visible || later.length === 0) return; const what = later[0]; later = later.slice(1); ask(what) }
    function ask(what) {
        if (visible) { later = later.concat([what]); return }
        of = what
        kind = 0
        values = (what.fields ?? []).map(f => f.value ?? "")
        fields.model = 0
        fields.model = values.length
        open()
    }
    function take(way) { accept(); if (way.then) way.then(values, (of.kinds ?? [])[kind]) }
    function put(i, text) { const all = values.slice(); all[i] = text; values = all }

    onOpened: { const first = fields.itemAt(0); if (first) { first.field.forceActiveFocus(Qt.OtherFocusReason); first.field.selectAll() } else (harm ? no : ways.itemAt(ways.count - 1))?.forceActiveFocus(Qt.TabFocusReason) }
    readonly property bool harm: of.ways[of.ways.length - 1]?.look === "danger"
    /// The button the keyboard stands on; a window that comes back to the front may have none
    function confirm() { for (let i = 0; i < ways.count; i++) if (ways.itemAt(i).activeFocus) return take(of.ways[i]); if (no.activeFocus || harm) reject(); else take(of.ways[of.ways.length - 1]) }

    width: 480
    height: contentItem.implicitHeight + topPadding + bottomPadding

    contentItem: Column {
        spacing: Theme.space3
        Shortcut { enabled: root.opened; sequences: ["Return", "Enter"]; onActivated: root.confirm() }
        Label { width: parent.width; text: root.of.title; textStyle: "title"; wrapMode: Text.Wrap }
        Label { visible: text !== ""; width: parent.width; text: root.of.text ?? ""; color: Theme.textMuted; wrapMode: Text.Wrap }
        Repeater {
            id: fields
            TextField {
                required property int index
                readonly property var what: root.of.fields?.[index] ?? ({})
                width: parent.width
                label: what.label ?? ""
                text: what.value ?? ""
                placeholderText: what.hint ?? ""
                echoMode: what.secret ? TextInput.Password : TextInput.Normal
                onTextChanged: root.put(index, text)
            }
        }
        Segmented { visible: !!root.of.kinds; height: visible ? implicitHeight : 0; model: root.of.kinds ?? []; currentIndex: root.kind; onActivated: i => root.kind = i }
        Item { width: 1; height: Theme.space1 }
        Row {
            anchors.right: parent.right
            spacing: Theme.space2
            Button { id: no; text: "Cancel"; variant: "quiet"; onClicked: root.reject() }
            Repeater {
                id: ways
                model: root.of.ways
                Button { required property var modelData; text: modelData.text; variant: modelData.look ?? "secondary"; onClicked: root.take(modelData) }
            }
        }
    }
}
