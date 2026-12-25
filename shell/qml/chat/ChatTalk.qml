// A talk: its head, the messages, and the field below them. What is read has a column of its own; the
// margin beside it holds the remarks. Where there is no room for a margin they stand in the field.
import QtQuick
import Quickshell
import Strix
import ".."

FocusScope {
    id: root

    required property var app
    /// ChatSession
    required property var session
    /// It stands beside another talk: a question on the side
    property bool beside: false
    readonly property bool wide: !root.beside && width > 860
    readonly property real note: 250
    readonly property real column: root.wide ? 640 : Math.min(640, width - 2 * root.air)
    readonly property real air: root.wide ? Math.max(Theme.space7, (width - root.column - Theme.space5 - root.note) / 2) : Math.max(Theme.space5, (width - 640) / 2)
    /// The remark that has just been made and is written next
    property int writing: -1
    /// { number, kind }: an answer that is being made into something
    property var making: null

    function toField() { field.take() }
    function type(letters) { field.type(letters) }
    function paste() { field.paste() }
    Keys.onPressed: event => { if (event.matches(StandardKey.Copy)) { root.copy(); event.accepted = true } }
    function make(message, kind) { root.making = { number: message.number, kind: kind }; Qt.callLater(() => Qt.callLater(roll.show, root.session.find(message.number))) }
    function takeBack(message) { const text = message.text; root.session.drop(message); if (root.session.typed === "") root.session.typed = text; root.toField() }
    onSessionChanged: { root.making = null; mark.of = null; roll.held = -1; roll.toEnd(); Qt.callLater(root.toField) }
    Component.onCompleted: Qt.callLater(root.toField)

    // ------------------------------------------------------------------ marking
    function picking(text, row) {
        if (mark.of && mark.of !== text) mark.of.picker.clear()
        mark.of = null
        roll.held = row
    }
    function picked(text, message, row) {
        if (!text.picker.some) { mark.of = null; roll.held = -1; return }
        mark.of = text
        mark.message = message
        roll.held = row
        mark.place()
    }
    /// The passage that is marked gets a remark, and one writes it
    function remark() {
        const passage = mark.of ? mark.of.passage() : null
        if (!passage) return false
        root.writing = root.session.mark({ message: mark.message.number, quote: passage.quote, nth: passage.nth })
        root.unpick()
        return true
    }
    function unpick() {
        if (!mark.of) return false
        const text = mark.of
        mark.of = null
        roll.held = -1
        text.picker.clear()
        return true
    }
    function copy() {
        if (!mark.of) return
        Quickshell.execDetached(["wl-copy", "--", mark.of.picker.text(true)])
        Sounds.play("copy")
    }
    /// Into the text with the keys, from the last answer upwards
    function read() { root.beyond(root.session.turns.count, -1) }
    function beyond(row, way) {
        for (let i = row + way; i >= 0 && i < root.session.turns.count; i += way) {
            if (root.session.turns.get(i).message.mine) continue
            roll.reveal(i)
            const turn = roll.made(i)
            if (turn && turn.text) { turn.text.enter(way); return }
        }
        if (way > 0) root.toField()
    }
    /// The last thing Livio said is changed
    function changeLast() {
        for (let i = root.session.turns.count - 1; i >= 0; i--) {
            const m = root.session.turns.get(i).message
            if (!m.mine || m.number === 0) continue
            roll.reveal(i)
            const turn = roll.made(i)
            if (turn) turn.change()
            return
        }
    }
    function again() { for (let i = root.session.turns.count - 1; i >= 0; i--) { const m = root.session.turns.get(i).message; if (!m.mine) { root.session.again(m.number, ""); return } } }
    function turn(pages) { roll.turn(pages) }
    function toEnd() { roll.toEnd() }
    function stay() { roll.stay() }
    function toStart() { roll.toStart() }
    function rename() { head.rename() }

    // ------------------------------------------------------------------ what is seen
    ChatHead { id: head; visible: !root.beside && !root.gone; app: root.app; session: root.session; x: root.air; width: parent.width - x - (root.wide ? Math.max(Theme.space5, root.air - Theme.space5) : root.air) }
    ChatRoll {
        id: roll
        pane: root
        anchors { left: parent.left; right: parent.right; top: head.visible ? head.bottom : parent.top; bottom: field.top; bottomMargin: Theme.space3 }
        edge: root.air
        column: root.column
        margin: root.wide
        visible: root.session.loaded
    }
    ChatWait { anchors.fill: roll; visible: !root.session.loaded; trouble: root.session.trouble; text: "The chat is being read"; onAgain: root.session.load() }

    // Beside the marked words: what can be done with them
    Rectangle {
        id: mark
        property Item of: null
        property var message: null
        property point at: Qt.point(0, 0)
        function place() { if (mark.of) mark.at = mark.of.mapToItem(root, mark.of.end()) }
        visible: mark.of !== null && mark.of.picker.some && mark.at.y > roll.y && mark.at.y < roll.y + roll.height
        x: Math.max(root.air, Math.min(root.width - width - Theme.space4, mark.at.x - Theme.space3))
        y: mark.at.y + Theme.space1
        width: go.width + 2
        height: Theme.control + 2
        radius: Theme.radiusMd + 1
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }
        Button { id: go; x: 1; y: 1; variant: "quiet"; focusPolicy: Qt.NoFocus; iconName: "message-square"; text: "Remark"; onClicked: root.remark(); Hint { of: go; text: "Say something about it"; keys: "Ctrl M" } }
        Connections { target: roll.flick; function onContentYChanged() { mark.place() } function onContentHeightChanged() { Qt.callLater(mark.place) } }
    }

    // The way back to the end, when one has gone up
    Rectangle {
        anchors { bottom: roll.bottom; bottomMargin: Theme.space1 }
        x: root.air + (root.column - width) / 2
        width: Theme.control
        height: width
        radius: Theme.radiusMd
        visible: roll.visible && !roll.following && !roll.atEnd
        color: Theme.surfaceRaised
        border { width: Theme.lineHair; color: Theme.borderStrong }
        ChatAct { anchors.fill: parent; iconName: "arrow-down"; says: "To the end"; keys: "Ctrl End"; onClicked: { roll.toEnd(); root.toField() } }
    }

    /// It could not be read, and nothing is known of it: then there is nobody to write to
    readonly property bool gone: root.session.trouble !== "" && root.session.who.length === 0
    readonly property string names: root.session.who.map(w => root.app.store.name(w)).join(", ")
    ChatField {
        id: field
        visible: !root.gone
        focus: true
        x: root.air
        width: root.column
        anchors { bottom: parent.bottom; bottomMargin: Theme.space4 }
        most: root.height * 0.36
        app: root.app
        session: root.session
        hint: root.session.several ? (root.session.who.length === 2 ? "Write to both" : "Write to all") + ", or to one with @"
            : root.session.busy ? (root.app.store.one(root.session.who[0] || "").state === "paused" ? "It is read once " + root.names + " goes on" : "Write in between, it is read after this step") : root.session.origin ? "Ask on the side" : "Write to " + root.names
        listed: !root.wide
        writing: root.writing
        onRemarked: root.writing = -1
        onSaid: roll.toEnd()
        onLast: root.changeLast()
        onCopied: root.copy()
        onFar: way => way > 0 ? roll.toEnd() : roll.toStart()
    }
}
