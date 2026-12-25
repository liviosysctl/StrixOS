// What Livio said, on a quiet plate at the right: the remarks that went with it, the files, the words.
// It can be changed: what came after it then goes, and the answer is written again.
import QtQuick
import Strix
import ".."

Item {
    id: root

    required property var pane
    required property var message
    property bool changing: false
    readonly property bool lost: root.message.state === "unsent"
    readonly property var pictures: root.message.files.filter(f => /^image\//.test(f.type || ""))
    readonly property var papers: root.message.files.filter(f => !/^image\//.test(f.type || ""))
    function spot() { return null }
    function change() { root.changing = true; Qt.callLater(() => { if (form.item) form.item.begin() }) }

    // As wide as its longest line; measured apart from the words, whose own width follows this one
    readonly property real long: Math.ceil(Math.max(0, ...root.message.text.split("\n").slice(0, 60).map(l => ChatProse.reach(l)))) + 2
    implicitHeight: said.height + (under.visible ? under.height + Theme.space1 : 0)
    HoverHandler { id: over }

    // look: plate because it is seen at a glance who said what, while the answers stand open on the page
    Rectangle {
        id: said
        x: root.width - width
        width: root.changing ? root.width : Math.min(root.width * 0.82, lines.wants + 2 * Theme.space3)
        height: (root.changing ? form.implicitHeight : lines.implicitHeight) + 2 * Theme.space2 + 2
        radius: Theme.radiusMd
        color: Theme.surfaceRaised
        opacity: root.message.state === "sending" ? 0.7 : 1

        Column {
            id: lines
            readonly property real wants: Math.max(root.long, passages.visible ? passages.wants : 0, files.visible ? 260 : 0, pictures.visible ? pictures.implicitWidth : 0)
            visible: !root.changing
            x: Theme.space3
            y: Theme.space2 + 1
            width: parent.width - 2 * x
            spacing: Theme.space2

            Column {
                id: passages
                property real wants: 0
                visible: root.message.passages.length > 0
                width: parent.width
                spacing: Theme.space2
                Repeater {
                    model: root.message.passages
                    Column {
                        id: passage
                        required property var modelData
                        width: passages.width
                        Component.onCompleted: passages.wants = Math.max(passages.wants, quote.implicitWidth, note.implicitWidth)
                        Label { id: quote; width: parent.width; elide: Text.ElideRight; textStyle: "motto"; color: Theme.textMuted; text: "“" + passage.modelData.quote.replace(/\s+/g, " ") + "”" }
                        Label { id: note; visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: ChatProse.size; lineHeight: ChatProse.line; text: passage.modelData.note || "" }
                    }
                }
            }
            Flow {
                id: pictures
                visible: root.pictures.length > 0
                width: parent.width
                spacing: Theme.space2
                Repeater { model: pictures.visible ? root.pictures : []; ChatPicture { required property var modelData; store: root.pane.app.store; file: modelData; onClicked: root.pane.app.show(modelData) } }
            }
            Column {
                id: files
                visible: root.papers.length > 0
                width: parent.width
                Repeater { model: root.papers; ChatFileLine { required property var modelData; x: -Theme.space2; width: files.width + 2 * Theme.space2; file: modelData; onClicked: root.pane.app.show(modelData) } }
            }
            TextEdit {
                id: own
                visible: root.message.text !== ""
                width: parent.width
                readOnly: true
                selectByMouse: true
                activeFocusOnPress: true
                textFormat: TextEdit.RichText
                wrapMode: TextEdit.Wrap
                color: Theme.text
                selectionColor: Theme.accentSoft
                selectedTextColor: Theme.text
                font { family: Theme.sans; pixelSize: ChatProse.size }
                text: "<div style=\"line-height:" + ChatProse.line + "px; white-space:pre-wrap\">" + root.message.text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>") + "</div>"
            }
        }
        Loader {
            id: form
            active: root.changing
            x: Theme.space3
            y: Theme.space2 + 1
            width: parent.width - 2 * x
            sourceComponent: Column {
                function begin() { words.forceActiveFocus(); words.cursorPosition = words.length }
                function send() {
                    const text = words.text.trim()
                    root.changing = false
                    if (text !== "" && text !== root.message.text) root.pane.session.change(root.message.number, text)
                    root.pane.toField()
                }
                spacing: Theme.space3
                ChatWords { id: words; width: parent.width; text: root.message.text; onSent: parent.send(); Keys.onEscapePressed: { root.changing = false; root.pane.toField() } }
                Item {
                    width: parent.width
                    height: Theme.control
                    Label { anchors { left: parent.left; right: acts.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; textStyle: "caption"; color: Theme.textMuted; text: "What was said after it is replaced." }
                    Row {
                        id: acts
                        anchors.right: parent.right
                        spacing: Theme.space1
                        Button { variant: "quiet"; text: "Cancel"; onClicked: { root.changing = false; root.pane.toField() } }
                        Button { text: "Send again"; onClicked: words.sent() }
                    }
                }
            }
        }
    }
    ChatActs {
        anchors { right: said.left; rightMargin: Theme.space1; verticalCenter: said.verticalCenter }
        visible: !root.changing && root.message.number > 0 && root.message.state !== "queued"
        near: over.hovered
        CopyButton { copies: root.message.text; near: true; focusPolicy: Qt.TabFocus }
        ChatAct { iconName: "pencil"; says: "Change it"; focusPolicy: Qt.TabFocus; onClicked: root.change() }
    }
    Item {
        id: under
        visible: root.lost || root.message.state === "queued"
        anchors { top: said.bottom; topMargin: Theme.space1; right: parent.right }
        width: parent.width
        height: root.lost ? Theme.control : 18
        Label {
            anchors { right: root.lost ? again.left : parent.right; rightMargin: root.lost ? Theme.space2 : 0; verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, parent.width - (root.lost ? again.width + Theme.space2 : 0))
            elide: Text.ElideRight
            textStyle: "caption"
            color: root.lost ? Theme.error : Theme.textMuted
            text: root.lost ? "Not sent. " + root.message.error : "Waits until it is read"
        }
        Row {
            id: again
            visible: root.lost
            anchors.right: parent.right
            Button { variant: "quiet"; text: "Take it back"; onClicked: root.pane.takeBack(root.message) }
            Button { text: "Try again"; onClicked: root.pane.session.send(root.message) }
        }
    }
}
