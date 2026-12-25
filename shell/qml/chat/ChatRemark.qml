// A note in the margin: what Livio has to say to a passage he marked. A hair line leads from the
// passage to it. It goes out with the message, together with the others.
import QtQuick
import Strix

Item {
    id: root

    /// { quote, note, writing }
    required property var modelData
    /// Where the passage stands
    property real at: 0
    implicitHeight: words.implicitHeight + 2

    Rectangle { x: -Theme.space5 + 2; y: 10 + root.at - root.y; width: Theme.space5 - Theme.space2; height: Theme.lineHair; color: Theme.accentText }
    Rectangle { visible: root.at < root.y; x: -Theme.space2 + 2; y: 10 + root.at - root.y; width: Theme.lineHair; height: root.y - root.at + 1; color: Theme.accentText }
    TextEdit {
        id: words
        width: parent.width - drop.width
        wrapMode: TextEdit.Wrap
        color: Theme.text
        selectionColor: Theme.accentSoft
        selectedTextColor: Theme.text
        font { family: Theme.sans; pixelSize: 13 }
        text: root.modelData.note
        focus: root.modelData.writing === true
        cursorVisible: root.modelData.writing === true
        cursorDelegate: Rectangle { width: 1; color: Theme.accent; visible: root.modelData.writing === true }
        Component.onCompleted: cursorPosition = length
    }
    HoverHandler { id: over }
    IconButton { id: drop; y: -6; anchors.right: parent.right; opacity: over.hovered || root.modelData.writing ? 1 : 0; iconName: "x"; Accessible.name: "Remove this remark" }
}
