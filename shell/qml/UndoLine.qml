// The line at the foot of a surface that says what was taken away and brings it back: for seven
// seconds, longer while the pointer is on it, with a click or Ctrl Z. The moon in front of it wanes as they pass, as
// in a Toast. What is taken away leaves the
// list at once; where that cannot be turned back (the clipboard history) it is
// really gone only when the line is.
//   UndoLine { id: undo; active: root.open }
//   undo.offer("Forgot “git log”", () => { … bring it back … }, () => { … delete it … })
import QtQuick
import Strix

Item {
    id: root

    /// The surface is open; when it closes there is nothing to undo any more
    property bool active: true
    property string text: ""
    /// The field that has the focus meanwhile: a text field keeps Ctrl Z for itself, so while it is
    /// empty the key is taken before it gets there
    property Item field: null
    property var restore: null
    property var commit: null
    readonly property bool shown: root.text !== ""

    /// A title in the line, not longer than one reads in passing
    function title(text) {
        const flat = text.replace(/\s+/g, " ").trim()
        return "“" + (flat.length > 42 ? flat.slice(0, 40) + "…" : flat) + "”"
    }
    /// `commit` may be left out where the thing is done already and `restore` turns it back
    function offer(text, restore, commit) {
        root.settle()
        root.restore = restore
        root.commit = commit || null
        root.text = text
        waning.restart()
    }
    /// It is not wanted back
    function settle() {
        const commit = root.commit
        root.clear()
        if (commit) commit()
    }
    function undo() {
        if (!root.shown) return
        const restore = root.restore
        root.clear()
        Sounds.play("add")
        if (restore) restore()
    }
    function clear() {
        waning.stop()
        root.text = ""
        root.restore = null
        root.commit = null
    }

    onActiveChanged: if (!root.active) root.settle()
    Component.onDestruction: root.settle()
    /// How long it can be taken back, in milliseconds
    property int life: 7000
    /// How much of the time is left, 1 to 0
    property real rest: 1
    NumberAnimation {
        id: waning
        target: root
        property: "rest"
        from: 1
        to: 0
        duration: root.life
        paused: running && hover.hovered
        onFinished: root.settle()
    }
    Shortcut { sequences: [StandardKey.Undo]; enabled: root.shown; onActivated: root.undo(); onActivatedAmbiguously: root.undo() }

    Connections {
        target: root.field ? root.field.Keys : null
        function onPressed(event) {
            if (!root.shown || root.field.text !== "" || !event.matches(StandardKey.Undo)) return
            root.undo()
            event.accepted = true
        }
    }

    visible: root.shown
    implicitHeight: root.shown ? Theme.control : 0
    height: implicitHeight

    HoverHandler { id: hover }
    // A figure of the time and not a motion; under reduced motion it goes in quarters
    Phase {
        id: moon
        x: Theme.space2
        width: Theme.icon
        anchors.verticalCenter: parent.verticalCenter
        full: Theme.reducedMotion ? Math.ceil(root.rest * 4) / 4 : root.rest
    }
    Label {
        x: moon.x + moon.width + Theme.space2
        width: parent.width - x - back.width - Theme.space2
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        textStyle: "caption"
        color: Theme.textMuted
        text: root.text
    }
    Row {
        id: back
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: Theme.space2
        // In a narrow panel what was taken away needs the room
        KeyCaps { visible: root.width > 360; keys: "Ctrl Z"; anchors.verticalCenter: parent.verticalCenter }
        Button { variant: "quiet"; text: "Undo"; onClicked: root.undo() }
    }
}
