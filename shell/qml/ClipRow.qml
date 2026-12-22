// One thing that was copied, in the clipboard history. The words begin where those typed in the
// field above do. What is code, a command, a path or an address is set in mono, so its signs can be
// told apart; before it stands only what says something: the colour itself, a link, a picture.
//   ClipRow { entry: modelData; selected: true; onClicked: root.pick(entry); onForget: root.forget(entry) }
import QtQuick
import Strix

ListRow {
    id: root

    /// { text, picture }: picture is the address of its preview, or ""
    required property var entry
    signal forget()

    readonly property bool isPicture: entry.picture !== ""
    readonly property string words: entry.text.replace(/\s+/g, " ").trim()
    readonly property bool isColour: /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(words)
    readonly property bool isLink: /^[a-z][a-z+]*:\/\/\S+$/i.test(words)
    readonly property bool isCode: !isPicture && (isColour || isLink || looksLikeCode(words))

    /// Whether signs matter in it. Prose may hold any of them once, so each rule asks for a pair of
    /// them or for the place where only code has them
    function looksLikeCode(s) {
        return /(^|\s)--?[a-z][\w-]*/i.test(s) && !/[.!?]$/.test(s)                 // a flag
            || /^(\$ |sudo |git |nix |nixos-|cd |ls |ssh |scp |rsync |curl |wget |docker |podman |kubectl |systemctl |journalctl |cargo |npm |npx |pnpm |python3? |pip |incus |hyprctl )/.test(s)
            || /^(~|\.{0,2})\/\S/.test(s)                                           // a path
            || /^[A-Za-z_]\w*=\S/.test(s)                                           // NAME=value
            || /^[\[{<].*[\]}>;]$/.test(s) || /\w\(.*\)\s*[;{]/.test(s) || /[{;]$/.test(s)
            || /\s(=>|->|==|!=|&&|\|\||\|)\s/.test(s) || /\$[({]/.test(s)
            || /^\S*[\d_\\=]\S*$/.test(s)                                           // one word with figures: a number, a hash, a host
    }

    text: words
    // A picture gets a taller row with itself at the right
    implicitHeight: isPicture ? 2 * Theme.control + Theme.space2 : Theme.control
    rightPadding: hovered ? Theme.control + Theme.space1 : Theme.space2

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
                color: root.isColour ? root.words : "transparent"
                border { width: Theme.lineHair; color: Theme.borderStrong }
            }
        }
        Label {
            id: line
            anchors { left: sign.right; leftMargin: Theme.space2; right: parent.right; verticalCenter: parent.verticalCenter }
            textStyle: root.isCode ? "code" : "body"
            text: root.words
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.selected || root.hovered ? Theme.text : Theme.textMuted
            Behavior on color { ColorAnimation { duration: Theme.durFast } }
        }
    }

    // What Delete does to the marked row, for the pointer
    IconButton {
        id: bin
        z: 1
        visible: root.hovered
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        iconName: "x"
        focusPolicy: Qt.NoFocus
        onClicked: root.forget()
        Hint { of: bin; text: "Forget" }
    }
    Image {
        visible: root.isPicture
        source: root.entry.picture
        // Clear of the cross, like the words
        anchors { right: parent.right; rightMargin: root.rightPadding; verticalCenter: parent.verticalCenter }
        height: 2 * Theme.control
        width: 6 * Theme.control
        sourceSize.height: 120
        fillMode: Image.PreserveAspectFit
        horizontalAlignment: Image.AlignRight
        asynchronous: true
    }
}
