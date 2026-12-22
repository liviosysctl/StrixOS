// A list one types into; a press, or Enter for the first, takes a line.
import QtQuick
import Strix

Column {
    id: finder
    property alias placeholder: field.placeholderText
    property alias text: field.text
    property alias input: field.field
    property var rows: []
    property string empty: ""
    signal taken(var row)
    signal asked()
    spacing: Theme.space1
    SearchField {
        id: field
        width: finder.width
        focus: true
        onAccepted: { finder.asked(); if (finder.rows.length) finder.taken(finder.rows[0]) }
    }
    Repeater {
        model: finder.rows
        Line { row: modelData; onPressed: finder.taken(modelData) }
    }
    Label { visible: finder.empty !== "" && finder.rows.length === 0; text: finder.empty; textStyle: "caption"; color: Theme.textMuted; width: finder.width; wrapMode: Text.Wrap }
}
