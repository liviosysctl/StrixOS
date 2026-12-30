// The clipboard history (Super V): what was copied, newest first, with what is pinned before it, and
// beside the list what is marked, as large as there is room (ClipPreview). Type to filter, Tab walks
// through the kinds, Shift Tab back, Up and Down choose, Enter copies it again, Shift Enter without its line breaks,
// Ctrl P pins it, Delete forgets it (Ctrl Z brings it back), Page Up and Down turn a long text, Esc
// closes. What else can be done with a thing stands under it with its key: Ctrl O opens an address,
// Ctrl D draws on a picture, Ctrl T copies the text in it, Ctrl S saves it as a file.
// The user service strix-clipboard keeps the history (wl-paste --watch cliphist store), the command
// strix-clipboard reads it and keeps the pins (ClipStore).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix

Scope {
    id: root

    property bool open: false
    property int selected: 0
    property string filter: ""
    /// What is shown: every kind, or one of them
    property string kind: ""
    readonly property var kinds: [
        { id: "", text: "All" }, { id: "text", text: "Text" }, { id: "link", text: "Links" },
        { id: "picture", text: "Pictures" }, { id: "colour", text: "Colours" }
    ]
    /// The ref of the entry that is being forgotten: not shown, and gone for good once it can no
    /// longer be brought back
    property string going: ""
    readonly property var left: store.entries.filter(e => e.ref !== root.going)
    readonly property var shown: root.left.filter(e => (root.kind === "" || e.kind === root.kind)
        && (root.filter === "" || e.text.toLowerCase().indexOf(root.filter) >= 0))
    readonly property var marked: root.shown[root.selected] || null
    // One entry less leaves the mark on the row that moved up, never on none
    onShownChanged: root.selected = Math.max(0, Math.min(root.selected, root.shown.length - 1))

    ClipStore { id: store }

    function show() {
        root.filter = ""
        root.kind = ""
        root.selected = 0
        root.open = true
        rows.positionViewAtBeginning()
        store.load()
    }

    function has(kind) { return kind === "" ? root.left.length > 0 : root.left.some(e => e.kind === kind) }
    /// The next kind there is something of, or the one before
    function walk(by) {
        const all = root.kinds, at = all.findIndex(k => k.id === root.kind)
        for (let i = 1; i <= all.length; i++) {
            const next = all[(at + by * i + i * all.length) % all.length].id
            if (next !== "" && !root.has(next)) continue
            root.turnTo(next)
            return
        }
    }
    function turnTo(kind) {
        root.kind = kind
        root.selected = 0
        rows.positionViewAtBeginning()
    }

    function done(icon, words) {
        Sounds.play("copy")
        Pill.say(icon, words)
        root.open = false
    }
    function pick(entry) {
        if (!entry) return
        store.run(["copy", entry.ref])
        root.done("clipboard", "Copied")
    }

    /// What ClipPreview offers for the marked entry, by its key or by a click
    function act(action) {
        const entry = root.marked
        if (!entry || !preview.can(action)) return
        if (action === "pin") root.pin(entry)
        else if (action === "line") {
            store.run(["copy", entry.ref, "--one-line"])
            root.done("clipboard", "Copied as one line")
        } else if (action === "open") {
            Quickshell.execDetached(["xdg-open", preview.link])
            root.open = false
        } else if (action === "ask") {
            // A picture as a file, words into the field; both are sent only there
            if (entry.kind !== "picture") Butler.ask(preview.words)
            else if (store.source(entry) !== "") Butler.ask("", [entry.file])
            else store.run(["pictures", entry.file.slice(entry.file.lastIndexOf("/") + 1)], () => Butler.ask("", [entry.file]))
            root.open = false
        } else if (action === "save") {
            store.run(["save", entry.ref], file => {
                if (file) Pill.say("download", "Saved in Pictures, Clipboard")
                else Pill.say("circle-alert", "The picture could not be saved")
            })
            root.open = false
        } else {
            // It may not be unpacked yet: the tools take a file
            const start = () => Quickshell.execDetached(["strix-capture", action, entry.file])
            if (store.source(entry) !== "") start()
            else store.run(["pictures", entry.file.slice(entry.file.lastIndexOf("/") + 1)], start)
            root.open = false
        }
    }

    /// A pin that is on its way: the key pressed twice is one after the other
    property bool pinning: false
    /// Pins an entry, or lets it go back into the history; the mark stays on it
    function pin(entry) {
        if (root.pinning) return
        root.pinning = true
        store.run([entry.pinned ? "unpin" : "pin", entry.ref], ref => {
            root.pinning = false
            if (!ref) { Pill.say("circle-alert", entry.pinned ? "It is still pinned" : "It could not be pinned"); return }
            Sounds.play(entry.pinned ? "remove" : "add")
            store.load(() => {
                const at = root.shown.findIndex(e => e.ref === ref)
                if (at >= 0) root.selected = at
            })
        })
    }

    function forget(entry) {
        if (!entry) return
        Sounds.play("remove")
        undo.offer("Forgot " + (entry.kind === "picture" ? "a picture" : undo.title(entry.text)),
            () => root.going = "", () => root.erase(entry))
        root.going = entry.ref
    }
    function erase(entry) {
        store.entries = store.entries.filter(e => e.ref !== entry.ref)
        root.going = ""
        store.run(["forget", entry.ref], () => { if (root.open) store.load() })
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { if (root.open) root.open = false; else root.show() }
        function clear(): void {
            const pins = store.entries.filter(e => e.pinned)
            store.run(["wipe"], () => store.load())
            store.entries = pins
            Sounds.play("remove")
            Pill.say("clipboard", pins.length > 0 ? "Only what is pinned is left in the clipboard history" : "The clipboard history is empty")
        }
        function isOpen(): bool { return root.open }
        function count(): int { return root.shown.length }
    }

    Presence { id: presence; open: root.open }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-clipboard"
        WlrLayershell.layer: WlrLayer.Overlay
        // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

        MouseArea { anchors.fill: parent; onClicked: root.open = false }

        Surface {
            id: board
            // The history is cut in from its field, like an engraving; what stands on it follows the pointer
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) board.engraveFrom(0.5, 0) }
            }
            elevation: "panel"
            // Opening: drops 8px into place from 97% while the scrim fades (motion.md)
            opacity: presence.shown
            scale: 0.97 + 0.03 * presence.shown
            transformOrigin: Item.Top
            transform: Translate { y: -Theme.space2 * (1 - presence.shown) }
            width: Math.min(1120, parent.width - 2 * Theme.space6)
            height: column.implicitHeight + 2 * Theme.space4
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: parent.height * 0.14 }

            MouseArea { anchors.fill: parent }

            Column {
                id: column
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space4 }
                spacing: Theme.space3

                Item {
                    width: parent.width
                    height: input.height

                    SearchField {
                        id: input
                        width: body.beside
                        soft: true
                        placeholderText: "Clipboard"
                        KeyCaps { keys: "Esc"; anchors.verticalCenter: parent.verticalCenter }
                        onTextChanged: { root.filter = text.toLowerCase(); root.selected = 0 }
                        onAccepted: root.pick(root.marked)
                    }
                    Segmented {
                        id: choice
                        x: body.beside + Theme.space5
                        anchors.verticalCenter: parent.verticalCenter
                        model: root.kinds.map(k => ({ text: k.text, enabled: k.id === "" || root.has(k.id) }))
                        onActivated: index => {
                            root.turnTo(root.kinds[index].id)
                            input.field.forceActiveFocus()
                        }
                        Binding { target: choice; property: "currentIndex"; value: root.kinds.findIndex(k => k.id === root.kind) }
                    }
                }

                Item {
                    id: body
                    /// How wide the list is beside the preview
                    readonly property real beside: Math.round(parent.width * 0.4)
                    width: parent.width
                    // The same for every kind and filter, so nothing moves while one looks; low where
                    // there is nothing at all
                    height: root.left.length === 0 ? nothing.implicitHeight : Math.min(18 * Theme.control, overlay.height * 0.62)

                    Contours {
                        id: nothing
                        visible: root.shown.length === 0 && store.loaded
                        anchors.fill: parent
                        sign: root.left.length === 0 ? "files" : "search"
                        title: root.left.length === 0 ? "Nothing copied yet" : "Nothing matches"
                        text: root.left.length === 0 ? "What you copy stands here, to be taken again." : "Another word finds it, or another kind."
                    }

                    ListView {
                        id: rows
                        width: body.beside
                        height: parent.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        // Closed, the rows and their pictures go; the entries stay for the next time
                        model: presence.present ? root.shown : []
                        currentIndex: root.selected
                        // The marked row keeps clear of the edges where the rows fade
                        highlightRangeMode: ListView.ApplyRange
                        preferredHighlightBegin: Theme.control
                        preferredHighlightEnd: height - Theme.control
                        highlightMoveDuration: Theme.durFast
                        delegate: ClipRow {
                            required property var modelData
                            required property int index
                            width: rows.width
                            entry: modelData
                            picture: store.source(modelData)
                            selected: index === root.selected
                            onClicked: root.pick(modelData)
                            onForget: root.forget(modelData)
                            Component.onCompleted: store.want(modelData)
                        }

                        // The pointer marks the row it rests on, so its preview can be reached: on the
                        // way there it crosses others. Only once it moved: a row that comes to lie
                        // under it is not chosen
                        HoverHandler {
                            id: over
                            property point last
                            property bool known: false
                            onHoveredChanged: { over.known = false; rest.stop() }
                            onPointChanged: {
                                const at = over.point.position
                                if (over.known && (at.x !== over.last.x || at.y !== over.last.y)) rest.restart()
                                over.last = at
                                over.known = over.hovered
                            }
                        }
                        Timer {
                            id: rest
                            interval: 90
                            onTriggered: {
                                const at = rows.indexAt(over.last.x, over.last.y + rows.contentY)
                                if (over.hovered && at >= 0) root.selected = at
                            }
                        }
                    }
                    FadeEdge { flick: rows }

                    ClipPreview {
                        id: preview
                        visible: root.marked !== null
                        x: body.beside + Theme.space5
                        width: parent.width - x
                        height: parent.height
                        entry: presence.present ? root.marked : null
                        store: store
                        onDone: action => root.act(action)
                        onValue: text => {
                            Quickshell.execDetached(["wl-copy", "--type", "text/plain", "--", text])
                            root.done("palette", "Copied " + text)
                        }
                    }
                }

                UndoLine { id: undo; width: parent.width; active: root.open; field: input.field }

                // As high as the line that takes its place
                Item {
                    visible: !undo.shown && root.left.length > 0
                    width: parent.width
                    height: Theme.control
                    Row {
                        x: Theme.space2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.space4
                        Repeater {
                            model: [{ keys: "Enter", text: "copy" }, { keys: "Delete", text: "forget" }, { keys: "Tab", text: "next kind" }]
                            Row {
                                required property var modelData
                                spacing: Theme.space2
                                KeyCaps { keys: parent.modelData.keys }
                                Label { height: Theme.mark; textStyle: "caption"; color: Theme.textFaint; text: parent.modelData.text }
                            }
                        }
                    }
                }
            }
        }

        Shortcut { sequence: "Down"; enabled: root.open; onActivated: root.selected = Math.min(root.selected + 1, root.shown.length - 1) }
        Shortcut { sequence: "Up"; enabled: root.open; onActivated: root.selected = Math.max(root.selected - 1, 0) }
        // The field takes these before a Shortcut hears of them. Inside a text that is typed Delete
        // belongs to the text, at its end and in an empty field to the marked row
        readonly property var letters: ({ [Qt.Key_O]: "open", [Qt.Key_D]: "draw", [Qt.Key_T]: "read", [Qt.Key_S]: "save", [Qt.Key_G]: "ask", [Qt.Key_P]: "pin" })
        Connections {
            target: input.field.Keys
            function onPressed(event) {
                const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                if (event.modifiers === Qt.ControlModifier && overlay.letters[event.key]) root.act(overlay.letters[event.key])
                else if (enter && event.modifiers & Qt.ShiftModifier && preview.can("line")) root.act("line")
                else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab) root.walk(event.key === Qt.Key_Backtab || event.modifiers & Qt.ShiftModifier ? -1 : 1)
                else if (event.key === Qt.Key_PageDown) preview.turn(1)
                else if (event.key === Qt.Key_PageUp) preview.turn(-1)
                else if (event.key === Qt.Key_Delete && input.field.cursorPosition === input.text.length && input.field.selectedText === "") root.forget(root.marked)
                else return
                event.accepted = true
            }
        }
        WayOut {
            name: "clipboard"
            open: root.open
            windows: [overlay]
            first: input.field
            onAsked: root.show()
            onDismissed: root.open = false
        }
        StepBack { field: input.field }
    }
}
