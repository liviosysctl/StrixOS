// One line of a list that is only read, parted from the one above it by a hair line.
//   Repeater { model: lines; LinedRow { required property string modelData; required property int index; first: index === 0; text: modelData } }
import QtQuick
import Strix

Item {
    id: root

    property alias text: words.text
    /// Nothing is above it that it has to be parted from
    property bool first: false

    width: parent ? parent.width : 0
    height: words.height + 2 * Theme.space2
    Rectangle { visible: !root.first; width: parent.width; height: Theme.lineHair; color: Theme.rowLine }
    Label { id: words; y: Theme.space2; width: parent.width; wrapMode: Text.WordWrap }
}
