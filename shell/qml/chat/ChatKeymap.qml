// Every key of the chat with what it does, once: the shortcuts are made from it and the sheet of
// Ctrl ? shows it. What a field or a text does with a key by itself has no `run`.
import QtQuick

Item {
    id: root

    required property var app
    /// ChatWindow
    required property var window
    readonly property var pane: root.window.pane
    readonly property var groups: [
        { name: "Writing", keys: [
            { keys: "Enter", text: "Send" },
            { keys: "Shift Enter", text: "A new line" },
            { keys: "Up", text: "Change the last message, from an empty field" },
            { keys: "@", text: "Name one of several" },
            { keys: "/", text: "A command" },
            { keys: "Ctrl O", text: "Add files", run: () => root.app.choose() },
            { keys: "Ctrl V", text: "Paste words, a picture or a file" },
            { keys: "Ctrl Shift O", text: "Send the window behind", run: () => root.app.windowPicture() },
            { keys: "Ctrl D", text: "Dictate, and stop dictating", run: () => root.app.dictate() },
            { keys: "Ctrl .", text: "Stop the answer", run: () => root.app.target.stop() },
            { keys: "Ctrl R", text: "Have the last answer written again", run: () => root.pane && root.pane.again() }] },
        { name: "Reading", keys: [
            { keys: "Ctrl Up", text: "Into the text", run: () => root.pane && root.pane.read() },
            { keys: "Shift Arrows", text: "Mark a passage" },
            { keys: "Ctrl M", text: "Say something about it", run: () => root.window.remark() },
            { keys: "Ctrl C", text: "Copy it" },
            { keys: "Page Up", text: "Further up", run: () => root.pane && root.pane.turn(-1) },
            { keys: "Page Down", text: "Further down", run: () => root.pane && root.pane.turn(1) },
            { keys: "Ctrl Home", text: "To the beginning", run: () => root.pane && root.pane.toStart() },
            { keys: "Ctrl End", text: "To the end", run: () => root.pane && root.pane.toEnd() },
            { keys: "Ctrl S", text: "Keep what was changed in a file" }] },
        { name: "Going about", keys: [
            { keys: "Ctrl N", text: "A new chat", run: () => root.app.fresh(false) },
            { keys: "Ctrl Shift N", text: "A private chat", run: () => root.app.fresh(true) },
            { keys: "Ctrl F", text: "Search all chats", run: () => root.window.search() },
            { keys: "Ctrl 1–9", text: "One of the staff, in their order" },
            { keys: "Ctrl Tab", text: "The next chat", run: () => root.window.along(1) },
            { keys: "Ctrl Shift Tab", text: "The chat before", run: () => root.window.along(-1) },
            { keys: "Ctrl I", text: "What this one remembers", run: () => root.app.toggle({ kind: "one", who: root.app.session.who[0] || "glados", part: 0 }) },
            { keys: "Ctrl L", text: "Files of this chat", run: () => { if (root.app.session.talk !== "") root.app.toggle({ kind: "files" }) } }] },
        { name: "This chat", keys: [
            { keys: "F2", text: "Rename", run: () => { if (root.app.session.talk !== "") root.app.rename(root.app.session.talk) } },
            { keys: "Ctrl P", text: "Pin, and unpin", run: () => { const s = root.app.session; if (s.talk !== "") root.app.store.change(s.talk, { pinned: !s.pinned }) } },
            { keys: "Ctrl E", text: "Export as Markdown", run: () => { if (root.app.session.talk !== "") root.app.exported(root.app.session.talk) } },
            { keys: "Escape", text: "One step back" },
            { keys: "Ctrl W", text: "Close the window", run: () => root.app.closing() },
            { keys: "Ctrl ?", text: "These keys", run: () => root.window.keys = !root.window.keys }] }
    ]
    // How Qt calls them; the question mark is on another key in every layout
    function sequence(keys) { return keys === "Ctrl ?" ? ["Ctrl+?", "Ctrl+Shift+?", "Ctrl+/", "F1"] : keys === "Page Up" ? ["PgUp"] : keys === "Page Down" ? ["PgDown"] : [keys.replace(/ /g, "+")] }

    // Each in an item: a shortcut finds its window through the item it stands in
    Repeater {
        model: [].concat(...root.groups.map(g => g.keys)).filter(k => k.run)
        Item { id: key; required property var modelData; Shortcut { sequences: root.sequence(key.modelData.keys); onActivated: key.modelData.run() } }
    }
    Repeater {
        model: 9
        Item { id: digit; required property int index; Shortcut { sequence: "Ctrl+" + (digit.index + 1); onActivated: { const one = root.app.store.staff[digit.index]; if (one) root.app.face(one.id) } } }
    }
}
