// A part of a page in the Strix app: its heading, at the right a word on it, a hair line, and what
// belongs to it under the line. The window is the plate, so nothing here draws another.
//   StrixAppGroup { title: "Other versions"; note: "2 kept"; Label { … } }
import QtQuick
import Strix

Column {
    id: root

    property string title
    property string note
    /// The room between what stands in it
    property int gap: 0
    default property alias inside: content.data

    width: parent ? parent.width : 0

    Item {
        width: parent.width
        height: name.implicitHeight + Theme.space2
        Label { id: name; width: parent.width - said.width - Theme.space3; textStyle: "heading"; elide: Text.ElideRight; text: root.title }
        Label { id: said; anchors { right: parent.right; baseline: name.baseline } textStyle: "caption"; color: Theme.textMuted; text: root.note }
    }
    Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.borderStrong }
    Column { id: content; width: parent.width; topPadding: Theme.space2; spacing: root.gap }
}
