// A note in the margin: what Livio has to say to a passage he marked. A hair line leads from the
// passage to it. It goes out with the message, together with the others.
import QtQuick
import Strix

Item {
    id: root

    required property var session
    /// Of ChatSession.remarks
    required property int key
    required property string note
    /// Where the passage stands, from here, and how far the line reaches to the left
    property real at: 0
    property real reach: Theme.space4
    /// It has just been made: the focus comes here
    property bool writing: false
    signal taken()
    onWritingChanged: root.wanted()
    Component.onCompleted: root.wanted()
    function wanted() { if (root.writing) Qt.callLater(() => { words.forceActiveFocus(); root.taken() }) }
    readonly property bool lit: words.activeFocus || over.hovered
    /// It was written; the focus goes back to the field
    signal done()

    implicitHeight: Math.max(20, words.implicitHeight) + 2

    Rectangle { x: -root.reach - Theme.space2; y: 11 + root.at; width: root.reach; height: Theme.lineHair; color: Theme.accentText }
    Rectangle { visible: root.at < 0; x: -Theme.space2; y: 11 + root.at; width: Theme.lineHair; height: 1 - root.at; color: Theme.accentText }
    ChatWords {
        id: words
        width: parent.width - drop.width
        text: root.note
        hint: "What about it?"
        font.pixelSize: 13
        onTextChanged: root.session.note(root.key, text)
        onSent: root.done()
        Accessible.name: "Remark"
        Keys.onEscapePressed: { if (text.trim() === "") root.session.unmark(root.key); root.done() }
    }
    HoverHandler { id: over }
    IconButton {
        id: drop
        y: -5
        anchors.right: parent.right
        opacity: root.lit || activeFocus ? 1 : 0
        iconName: "x"
        Accessible.name: "Remove this remark"
        onClicked: root.session.unmark(root.key)
    }
}
