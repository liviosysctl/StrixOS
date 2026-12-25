// What goes with the message in the field: the files, and, where there is no margin beside the talk,
// the remarks with their passages.
import QtQuick
import Strix

Column {
    id: root

    required property var session
    /// Show all remarks here; else only those that have no place in the margin
    property bool listed: false
    /// The remark that has just been made gets the focus
    property int writing: -1
    signal done()
    signal taken()
    // Not over the visibility of the two parts: that is false as long as this is
    readonly property int listing: root.listed ? root.session.remarks.count : root.session.loose
    visible: root.listing > 0 || root.session.attached.length > 0
    spacing: Theme.space2

    Column {
        id: remarks
        visible: root.listing > 0
        width: parent.width
        spacing: Theme.space2
        Repeater {
            model: root.session.remarks
            Item {
                id: remark
                required property int key
                required property int message
                required property string quote
                required property string note
                width: remarks.width
                height: both.implicitHeight
                visible: root.listed || remark.message === 0
                readonly property bool writing: root.writing === remark.key
                onWritingChanged: remark.wanted()
                Component.onCompleted: remark.wanted()
                function wanted() { if (remark.writing && remark.visible) Qt.callLater(() => { words.forceActiveFocus(); root.taken() }) }
                Column {
                    id: both
                    x: Theme.space2
                    width: parent.width - Theme.control - x
                    spacing: 1
                    Label { width: parent.width; elide: Text.ElideRight; textStyle: "motto"; color: Theme.textMuted; text: "“" + remark.quote.replace(/\s+/g, " ") + "”" }
                    ChatWords {
                        id: words
                        width: parent.width
                        text: remark.note
                        hint: "What about it?"
                        Accessible.name: "Remark"
                        onTextChanged: root.session.note(remark.key, text)
                        onSent: root.done()
                        Keys.onEscapePressed: { if (text.trim() === "") root.session.unmark(remark.key); root.done() }
                    }
                }
                IconButton { anchors.right: parent.right; iconName: "x"; Accessible.name: "Remove this remark"; onClicked: root.session.unmark(remark.key) }
            }
        }
    }
    Flow {
        id: files
        visible: root.session.attached.length > 0
        x: Theme.space2
        width: parent.width - 2 * x
        spacing: Theme.space3
        Repeater {
            model: root.session.attached
            Row {
                id: file
                required property var modelData
                spacing: Theme.space1
                opacity: file.modelData.busy ? 0.6 : 1
                Icon { anchors.verticalCenter: parent.verticalCenter; name: /^image\//.test(file.modelData.type || "") ? "image" : "file-text" }
                Label { anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, 220); elide: Text.ElideMiddle; text: file.modelData.name }
                IconButton { iconName: "x"; Accessible.name: "Do not send " + file.modelData.name; onClicked: root.session.detach(file.modelData.key) }
            }
        }
    }
}
