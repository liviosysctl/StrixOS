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
    /// Somebody is asked: the light goes through the cells beside `empty` until the answer is there
    property bool waits: false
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
    Row {
        visible: finder.empty !== "" && finder.rows.length === 0
        spacing: Theme.space2
        WaitCells { visible: finder.waits; running: visible; width: Theme.icon; anchors.verticalCenter: parent.verticalCenter }
        Label { text: finder.empty; textStyle: "caption"; color: Theme.textMuted; width: finder.width - (finder.waits ? Theme.icon + Theme.space2 : 0); wrapMode: Text.Wrap }
    }
}
