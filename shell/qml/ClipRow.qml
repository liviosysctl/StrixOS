// One thing that was copied, in the clipboard history. The words begin where those typed in the
// field above do. What is code, a command, a path or an address is set in mono, so its signs can be
// told apart; before it stands only what says something: the colour itself, a link, a picture. What
// is pinned has a pin at its right.
//   ClipRow { entry: modelData; picture: store.source(modelData); selected: true; onClicked: root.mark(index); onForget: root.forget(entry) }
import QtQuick
import Strix

ListRow {
    id: root

    /// An entry of ClipStore, and the address of its picture once that is there
    required property var entry
    property url picture
    signal forget()

    readonly property bool isPicture: entry.kind === "picture"
    readonly property bool isColour: entry.kind === "colour"
    readonly property bool isLink: entry.kind === "link"
    readonly property bool isCode: isColour || isLink || !isPicture && kinds.looksLikeCode(entry.text)

    text: entry.text
    // A picture gets a taller row with itself at the right
    implicitHeight: isPicture ? 2 * Theme.control + Theme.space2 : Theme.control
    rightPadding: hovered || entry.pinned ? Theme.control + Theme.space1 : Theme.space2

    ClipKinds { id: kinds }

    contentItem: Item {
        Item {
            id: sign
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.icon
            height: Theme.icon
            Icon {
                visible: name !== ""
                anchors.centerIn: parent
                name: root.isPicture ? "image" : root.isLink ? "globe" : ""
                color: line.color
                hovered: root.hovered
            }
            Rectangle {
                visible: root.isColour
                anchors.fill: parent
                radius: Theme.radiusSm
                color: root.isColour ? root.entry.colour : "transparent"
                border { width: Theme.lineHair; color: Theme.borderStrong }
            }
        }
        Label {
            id: line
            anchors { left: sign.right; leftMargin: Theme.space2; right: parent.right; rightMargin: root.isPicture ? thumb.width + Theme.space2 : 0; verticalCenter: parent.verticalCenter }
            textStyle: root.isCode ? "code" : "body"
            text: root.isPicture ? root.entry.width + " × " + root.entry.height : root.entry.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.selected || root.hovered ? Theme.text : Theme.textMuted
            Behavior on color { ColorAnimation { duration: Theme.durFast } }
        }
    }

    Icon {
        visible: root.entry.pinned && !root.hovered
        anchors { right: parent.right; rightMargin: (Theme.control - width) / 2; verticalCenter: parent.verticalCenter }
        name: "pin"
        color: Theme.accentText
    }
    // What Delete does to the marked row, for the pointer
    IconButton {
        id: bin
        z: 1
        visible: root.hovered
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        iconName: "x"
        focusPolicy: Qt.NoFocus
        Accessible.name: "Forget"
        onClicked: root.forget()
        Hint { of: bin; text: "Forget"; keys: "Delete" }
    }
    Image {
        id: thumb
        visible: root.isPicture
        source: root.picture
        // Clear of the cross and of the pin, like the words
        anchors { right: parent.right; rightMargin: Theme.control + Theme.space1; verticalCenter: parent.verticalCenter }
        height: 2 * Theme.control
        width: 4 * Theme.control
        sourceSize.height: 120
        fillMode: Image.PreserveAspectFit
        horizontalAlignment: Image.AlignRight
        asynchronous: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
    }
}
