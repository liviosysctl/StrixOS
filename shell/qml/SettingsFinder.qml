// Finds one of many by typing: a time zone, a keyboard layout, an app for a hotkey. The one who
// shows it looks things up on `typed` and gives them back as `results`; `taken` tells the choice.
// Up and Down move, Enter takes, Escape empties the field first.
//   SettingsFinder { results: page.found; onTyped: text => page.find(text); onTaken: entry => ... }
import QtQuick
import Strix

Column {
    id: root

    property alias placeholderText: field.placeholderText
    property alias text: field.text
    readonly property alias field: field.field
    /// [{ text, detail, icon, value }]
    property var results: []
    /// The value of the one in use, marked in the list
    property var current: undefined
    /// Said when something was typed and nothing found
    property string none: "Nothing found. Try another word."
    property int at: 0
    signal typed(string text)
    signal taken(var entry)
    /// Enter with nothing left to choose
    signal passed()

    function clear() { field.text = "" }

    spacing: Theme.space1

    SearchField {
        id: field
        width: parent.width
        soft: true
        onTextChanged: { root.at = 0; root.typed(text.trim()) }
        onAccepted: if (root.results[root.at]) root.taken(root.results[root.at]); else root.passed()
        Keys.onDownPressed: event => { if (root.results.length > 0) root.at = Math.min(root.at + 1, root.results.length - 1); else event.accepted = false }
        Keys.onUpPressed: event => { if (root.at > 0) root.at -= 1; else event.accepted = false }
        Keys.onEscapePressed: event => { event.accepted = text !== ""; text = "" }
    }
    Repeater {
        model: root.results
        ListRow {
            required property var modelData
            required property int index
            width: root.width
            iconName: modelData.icon || ""
            text: modelData.text
            detail: modelData.detail || ""
            selected: field.field.activeFocus ? index === root.at : modelData.value !== undefined && modelData.value === root.current
            focusPolicy: Qt.NoFocus
            onClicked: root.taken(modelData)
        }
    }
    Label {
        visible: root.none !== "" && field.text.trim() !== "" && root.results.length === 0
        x: Theme.space2
        width: parent.width - 2 * x
        textStyle: "caption"
        color: Theme.textMuted
        wrapMode: Text.WordWrap
        text: root.none
    }
}
