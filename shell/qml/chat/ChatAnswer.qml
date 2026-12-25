// What one of the staff answered: plain text, since it is what one came to read. In a talk with
// several each says who it is. Under it the files that came out of it, where it is from, and the
// question that waits.
import QtQuick
import Strix
import ".."

Item {
    id: root

    required property var pane
    required property var message
    required property int index
    property bool last: false
    property var marks: []
    readonly property bool several: root.pane.session.several
    readonly property bool writing: root.message.state === "writing"
    /// It has reached what it may cost today; the message is written further once it goes on
    readonly property bool paused: root.writing && root.pane.app.store.one(root.message.who).state === "paused"
    readonly property bool broken: root.message.state === "failed" || root.message.state === "stopped"
    /// Livio is asked something: until he answered there is nothing else to do with it
    readonly property bool waits: root.message.asks !== null && root.message.decided === ""
    readonly property bool usable: !root.writing && !root.waits && root.message.text !== ""
    readonly property Item text: words
    signal placed()
    function spot(quote, nth) { const p = words.spot(quote, nth); return p ? words.mapToItem(root, p.x, p.y) : null }

    implicitHeight: all.implicitHeight + (root.last && root.usable ? Theme.space1 + Theme.control : 0)
    HoverHandler { id: over }

    StaffMark { visible: root.several; who: root.message.who; size: 22 }
    Column {
        id: all
        x: root.several ? 22 + Theme.space3 : 0
        width: root.width - x
        spacing: Theme.space3
        onPositioningComplete: root.placed()

        Label { visible: root.several; height: 22; textStyle: "label"; text: root.pane.app.store.name(root.message.who) }
        ChatSteps {
            visible: root.message.steps.length > 0 || root.writing && !root.paused && root.message.text === ""
            width: parent.width
            steps: root.message.steps
            took: root.message.took
            open: root.message.unfolded
            running: root.writing && !root.paused
            onToggled: { root.pane.stay(); root.message.unfolded = !root.message.unfolded }
        }
        ChatText {
            id: words
            visible: root.message.text !== ""
            width: parent.width
            source: root.message.text
            marks: root.marks
            onPlaced: root.placed()
            onPicking: root.pane.picking(words, root.index)
            onPicked: root.pane.picked(words, root.message, root.index)
            onFollowed: link => root.pane.app.follow(link)
            onBeyond: way => root.pane.beyond(root.index, way)
        }
        Item {
            visible: root.broken
            width: parent.width
            height: Theme.control
            Label {
                anchors { left: parent.left; right: retry.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                color: root.message.state === "failed" ? Theme.error : Theme.textMuted
                text: root.message.state === "stopped" ? "Stopped." : "This answer broke off. " + root.pane.app.store.link.plain(root.message.error)
            }
            Button { id: retry; anchors.right: parent.right; visible: root.message.state === "failed"; text: "Try again"; onClicked: root.pane.session.again(root.message.number, "") }
        }
        Column {
            visible: root.message.files.length > 0
            width: parent.width
            Repeater {
                model: root.message.files
                ChatFileLine {
                    required property var modelData
                    x: -Theme.space2
                    width: all.width + 2 * Theme.space2
                    file: modelData
                    selected: root.pane.app.besideFile === modelData.id
                    onClicked: root.pane.app.show(modelData)
                }
            }
        }
        ChatSources { visible: root.message.sources.length > 0; x: -Theme.space2; width: parent.width + 2 * Theme.space2; sources: root.message.sources }
        Loader { active: root.message.asks !== null; visible: active; width: parent.width; sourceComponent: ChatAsk { asks: root.message.asks; decided: root.message.decided; onAnswered: yes => root.pane.session.decide(root.message, yes) } }
        Loader {
            active: root.pane.making !== null && root.pane.making.number === root.message.number
            visible: active
            width: parent.width
            sourceComponent: ChatMake { pane: root.pane; kind: root.pane.making.kind; source: root.message.text }
        }
    }
    ChatAfter {
        id: after
        x: all.x - (Theme.control - Theme.icon) / 2
        y: all.implicitHeight + (root.last ? Theme.space1 : 1)
        visible: root.usable
        opacity: root.last || over.hovered || near.hovered || after.activeFocus ? 1 : 0
        message: root.message
        pane: root.pane
        HoverHandler { id: near }
    }
}
