// What stands in the window Files: the list at the left, one folder or two side by side on the picture of the desktop
// behind smoked glass, and what can be done with what is chosen. Everything it does can be taken back with Ctrl Z;
// nothing is written over, and nothing is deleted for good without a question (FilesDeeds).
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import "FilesWords.js" as Words

Stage {
    id: root

    required property string start
    signal gone()
    property bool split: false
    property bool second: false
    readonly property FilesPane pane: second && split ? two.item : one
    readonly property FilesPane other: second && split ? one : two.item
    // The keys go along where they were on the other side
    onSecondChanged: { const was = second ? one : two.item, now = second ? two.item : one; if (was?.activeFocus) now?.forceActiveFocus() }
    readonly property real air: split ? Theme.space4 : Theme.space5

    /// What another program asks for (FilesAnswer), and what is chosen from the beginning
    property var request: null
    property var shown: []
    /// The first of these is looked at, too
    property bool looks: false
    signal answered(var answer)

    FilesStore { id: files; onFailed: text => root.say(text); onReturned: root.refresh() }
    FilesDeeds {
        id: deeds
        store: files; pane: root.pane; other: root.split ? root.other : null
        onSaid: (text, undo) => root.say(text, undo)
        onRefreshed: root.refresh()
        onRenaming: things => names.ask(things)
        onAsked: what => question.ask(what)
    }

    // What is pinned, the same in every window
    property var pins: []
    property bool kept: false
    property string known: ""
    onPinsChanged: { const text = JSON.stringify({ pins: pins }); if (kept && text !== known) { known = text; file.setText(text) } }
    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix-files/window.json"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { root.known = text(); try { root.pins = JSON.parse(text()).pins ?? [] } catch (e) {} root.kept = true }
        onLoadFailed: root.kept = true
    }
    /// In one line, whatever another program had to say
    function say(text, undo) { toast.show(text.length > 100 ? text.slice(0, 64) + "…" + text.slice(-34) : text, undo ?? null) }
    function pin(path) {
        if (path === "trash:" || pins.concat(files.folders.map(f => f.path)).includes(path)) return say(deeds.called(path) + " is at the left already")
        pins = pins.concat(path)
        say(deeds.called(path) + " is pinned")
    }

    /// To the folder beside
    function over(things, copies) {
        if (other.path === pane.path) say("Both sides show the same folder")
        else deeds.drop(things.map(e => e.path), other.path, copies)
    }
    function refresh() { one.refresh(); two.item?.refresh(); files.look() }
    function act(what, things) { if (what === "with") opens.ask(things[0].path); else if (what === "enter") root.enter(things); else deeds.act(what, things) }
    /// While a program waits for a file, that is what opening one means
    function enter(things) {
        if (answer.item) return answer.item.take()
        const open = () => { for (const e of things) files.open(e.path) }
        if (things.length < 10) open()
        else question.ask({ title: "Open " + things.length + " files?", text: "All of them open at once.", ways: [{ text: "Open", look: "primary", then: open }] })
    }

    function across() {
        if (!split) { second = false; split = true; Qt.callLater(() => { root.second = true; root.pane.forceActiveFocus() }) }
        else { split = false; second = false; one.forceActiveFocus() }
    }
    function close() { if (!pane.dropTab(pane.tab)) { if (split) { if (second) across(); else { one.go(two.item.path); across() } } else gone() } }

    // To save something one writes its name first
    Component.onCompleted: Qt.callLater(() => { if (answer.item?.saves) answer.item.write() })

    readonly property bool free: !look.opened && !names.opened && !question.opened && !opens.opened
    component Key: Shortcut { enabled: root.free }
    Key { sequences: ["Ctrl+T"]; onActivated: root.pane.addTab() }
    Key { sequences: ["Ctrl+W"]; onActivated: root.close() }
    Key { sequences: ["Ctrl+Tab"]; onActivated: root.pane.takeTab((root.pane.tab + 1) % root.pane.tabs.length) }
    Key { sequences: ["Ctrl+Shift+Tab", "Ctrl+Backtab"]; onActivated: root.pane.takeTab((root.pane.tab + root.pane.tabs.length - 1) % root.pane.tabs.length) }
    Key { sequences: ["F3"]; onActivated: root.across() }
    Key { sequences: ["F6"]; onActivated: if (root.split) { root.second = !root.second; root.pane.forceActiveFocus() } }
    Key { sequences: ["F5"]; onActivated: if (root.split && !root.pane.bin && !root.other.bin) root.over(root.pane.things, true); else root.refresh() }
    Key { sequences: ["Ctrl+L", "F7"]; onActivated: root.pane.write() }
    Key { sequences: [StandardKey.Find]; onActivated: side.search() }
    Key { sequences: [StandardKey.Back]; onActivated: root.pane.back() }
    Key { sequences: [StandardKey.Forward]; onActivated: root.pane.onward() }
    Key { sequences: ["Alt+Up"]; onActivated: root.pane.up() }
    Key { sequences: ["Ctrl+H"]; onActivated: root.pane.hidden = !root.pane.hidden }
    Key { sequences: ["Ctrl+1"]; onActivated: root.pane.show("list") }
    Key { sequences: ["Ctrl+2"]; onActivated: root.pane.show("tiles") }
    Key { sequences: ["Ctrl+D"]; onActivated: root.pin(root.pane.current?.folder ? root.pane.current.path : root.pane.path) }
    Key { sequences: ["Ctrl+Shift+N"]; onActivated: root.act("folder", []) }
    Key { sequences: ["F4"]; onActivated: root.act("terminal", []) }
    // Where one writes these belong to the field
    component Own: Shortcut { enabled: root.free && root.pane.activeFocus && !root.pane.writes }
    Own { sequences: ["F2"]; onActivated: root.act("rename", root.pane.things) }
    Own { sequences: ["Delete"]; onActivated: root.act("trash", root.pane.things) }
    Own { sequences: ["Shift+Delete"]; onActivated: root.act("erase", root.pane.things) }
    Own { sequences: [StandardKey.Copy]; onActivated: root.act("copy", root.pane.things) }
    Own { sequences: [StandardKey.Cut]; onActivated: root.act("cut", root.pane.things) }
    Own { sequences: [StandardKey.Paste]; onActivated: root.act("paste", []) }
    Own { sequences: [StandardKey.SelectAll]; onActivated: root.pane.all() }
    // While the message with Undo stands, the keys are its own
    Shortcut { enabled: root.free && !root.pane.writes && !(toast.opened && toast.undo) && !side.typing; sequences: [StandardKey.Undo]; onActivated: deeds.undo() }
    Own { sequences: ["Ctrl+Shift+C"]; onActivated: root.act("path", root.pane.things) }

    FilesGlass { id: ground; anchors.fill: parent; side: side.width }
    Lit { lies: 0; dust: 0; radius: Theme.space4 }

    FilesSide {
        id: side
        height: parent.height
        store: files
        path: root.pane?.path ?? ""
        pins: root.pins
        title: root.request?.title || "Files"
        onOpened: path => { clear(); root.pane.go(path); root.pane.forceActiveFocus() }
        onEjected: drive => deeds.eject(drive)
        onMounted: uri => deeds.mount(uri, "", "")
        onConnecting: deeds.connect()
        onUnpinned: path => root.pins = root.pins.filter(p => p !== path)
        onSearched: words => root.pane.search(words, inside)
        onDropped: (paths, to, copies) => deeds.drop(paths, to, copies)
        Keys.onReturnPressed: if (words !== "") root.pane.forceActiveFocus()
        Keys.onDownPressed: if (words !== "") root.pane.forceActiveFocus()
        Keys.onEscapePressed: root.pane.forceActiveFocus()
    }

    Item {
        id: floor
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: answer.top }

        FilesPane {
            id: one
            width: root.split ? Math.floor(parent.width / 2) : parent.width
            height: parent.height
            store: files; name: "a"; glass: ground; air: root.air; start: root.start
            active: root.pane === one; alone: !root.split; request: answer.item; lenient: root.request !== null; shown: root.shown; looks: root.looks
            onUsed: root.second = false
            onActiveFocusChanged: if (activeFocus) root.second = false
            onSaid: (text, undo) => root.say(text, undo)
            onLooked: of => look.show(of)
            onAsked: (what, things) => { root.second = false; root.act(what, things) }
            onPinned: path => root.pin(path)
            onEmptied: all => deeds.empty(all)
            onDropped: (paths, to, copies) => deeds.drop(paths, to, copies)
            onEnded: side.clear()
            Component.onCompleted: forceActiveFocus()
        }
        Rectangle { visible: root.split; x: one.width; width: Theme.lineHair; height: parent.height; color: Theme.border }
        Loader {
            id: two
            active: root.split
            x: one.width + 1
            width: parent.width - x
            height: parent.height
            sourceComponent: FilesPane {
                id: beside
                store: files; name: "b"; glass: ground; air: root.air; start: one.bin ? files.home : one.path
                active: root.pane === beside; alone: false; request: answer.item; lenient: root.request !== null
                onUsed: root.second = true
                onActiveFocusChanged: if (activeFocus) root.second = true
                onSaid: (text, undo) => root.say(text, undo)
                onLooked: of => look.show(of)
                onAsked: (what, things) => { root.second = true; root.act(what, things) }
                onPinned: path => root.pin(path)
                onEmptied: all => deeds.empty(all)
                onDropped: (paths, to, copies) => deeds.drop(paths, to, copies)
                onEnded: side.clear()
            }
        }

        PickBar {
            readonly property var things: root.pane?.things ?? []
            /// Not all of it has room; the menu has the rest
            readonly property bool brief: root.split && parent.width < 700
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.space4 }
            width: Math.min(implicitWidth + 90, parent.width - 2 * Theme.space4)
            count: things.length > 1 && !root.request ? things.length : 0
            actions: root.pane?.bin ? [{ text: "Bring back", icon: "undo-2", does: "restore" }, { text: "Delete for good", icon: "x", does: "erase" }]
                : root.pane?.past ? [{ text: "Bring back", icon: "undo-2", does: "here" }]
                : [{ text: "Copy", icon: "copy", does: "copy" }].concat(brief ? [] : [{ text: "Rename", icon: "pencil", does: "rename" }, { text: "Pack", icon: "archive", does: "pack" }]).concat(root.split ? [{ text: "To the other side", icon: "arrow-right", does: "over" }] : []).concat({ text: "Trash", icon: "trash-2", does: "trash" })
            onActed: i => { const does = actions[i].does; if (does === "over") root.over(things, false); else root.act(does, things) }
            onCleared: root.pane.chosen = []
        }
    }

    FilesLook {
        id: look
        store: files
        onStepped: by => { let i = root.pane.at; do i += by; while (root.pane.rows[i]?.folder); if (root.pane.rows[i]) { root.pane.point(i); show(root.pane.rows[i]) } }
        onBrought: version => { close(); deeds.bring([version.path], Words.folderOf(of.path), "The earlier version stands beside it") }
        onOpens: { close(); root.enter([of]) }
        onAsked: what => { close(); root.act(what, [of]) }
    }
    FilesRename { id: names; onRenamed: plan => deeds.rename(plan); onClosed: root.pane.forceActiveFocus() }
    FilesQuestion { id: question; onClosed: if (visible || later.length > 0) return; else if (answer.item?.saves) answer.item.write(); else root.pane.forceActiveFocus() }
    FilesWith { id: opens; store: files; onClosed: root.pane.forceActiveFocus() }
    Loader {
        id: answer
        active: root.request !== null
        anchors { left: side.right; right: parent.right; bottom: parent.bottom }
        height: item?.height ?? 0
        sourceComponent: FilesAnswer {
            store: files; request: root.request; pane: root.pane
            onAsked: what => question.ask(what)
            onAnswered: what => root.answered(what)
            onCancelled: root.gone()
        }
    }
    Toast { id: toast }

    MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.BackButton | Qt.ForwardButton; onClicked: event => event.button === Qt.BackButton ? root.pane.back() : root.pane.onward() }
}
