// The name of a tile, with a word beside it.
import QtQuick
import Strix

Item {
    id: root
    property string text
    property string note
    /// How much stands at its right
    property real beside: 0
    x: Theme.space4 + 2
    y: Theme.space3 + 2
    width: parent.width - x - 60 - beside
    height: 38
    Label { id: name; text: root.text; textStyle: "title" }
    Label { anchors { left: name.right; leftMargin: Theme.space3; right: parent.right; baseline: name.baseline } text: root.note; color: Theme.textMuted; elide: Text.ElideRight }
}
