// The sidebar of GLaDOS (Super A): a sheet at the right edge over the dimmed desktop with three
// views, Chat, To-dos, Notes and Staff. Everything goes through strix-assistant (Backend "assistant"),
// which holds the sign-in to the homelab and talks to GLaDOS and the backend of the Strix app.
//
// Chat: one conversation at a time, "New" starts another. What GLaDOS wants to do and may not do
// on her own (delete, unlink) waits as an Approval under her answer. To-dos: the open ones, a tick
// closes one, the field adds one. Notes: the newest twenty, the field adds one (first line the
// title); a to-do one of the staff filed says so. Staff: the messages of GLaDOS, the cores and the
// turrets not acknowledged yet, each beside the face of who wrote it (StaffMark), "Got it"
// acknowledges one, "Answer" opens a new chat with the message as its context. Signed out, the
// sheet offers the sign-in: the code shows here and the browser opens.
// What was ticked or acknowledged can be brought back for a moment (UndoLine), and what could not
// be sent goes back into its field. Page Up and Page Down scroll without leaving the field.
// Esc empties the field that is typed in, puts away the message that is answered, then closes the
// sheet, as a click beside it does.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix
import Strix.Shell
import "ApDue.js" as Due

Scope {
    id: root

    property bool open: false
    /// 0 Chat, 1 To-dos, 2 Notes, 3 Staff
    property int view: 0
    property var status: null
    readonly property bool signedIn: root.status !== null && root.status.signed_in === true
    /// The service did not answer: nothing to show and nothing to wait for
    property bool away: false
    /// What the view shows is still on its way
    property bool loading: false
    /// It could not be read: an empty list means nothing then
    property bool unread: false
    readonly property string blank: root.loading ? "One moment." : root.unread ? "The list could not be read." : ""
    property var login: null

    property string conversation: ""
    /// The turns shown: { role: "user" | "assistant", text, actions?, pending? }
    property var turns: []
    property bool thinking: false

    property var todos: []
    property var notes: []
    property var messages: []
    readonly property var names: Staff.names
    function loadMessages() {
        root.loading = root.messages.length === 0
        assistant.call("messages", { limit: 50 }, r => {
            root.loading = root.unread = false
            root.messages = (r || []).filter(m => !m.acked_at)
            Staff.waiting = root.messages
        })
    }
    function ack(id) {
        root.messages = root.messages.filter(m => m.id !== id)
        Staff.acknowledged(id)
        assistant.call("ack", { id: id }, () => {})
    }
    /// "Got it": told to the backend, which cannot take it back, only once the line that can is gone
    function gotIt(m) {
        const before = root.messages
        root.messages = root.messages.filter(other => other.id !== m.id)
        undo.offer("Got it: " + undo.title(m.text), () => root.messages = before, () => root.ack(m.id))
    }
    // The bar shows that she is at work on what he asked while this is closed (StaffSign)
    Binding { target: Staff; property: "working"; value: root.thinking }
    Binding { target: Staff; property: "watched"; value: root.open }
    property string error: ""

    function show(which) {
        if (which !== undefined) root.view = which
        root.open = true
        root.refresh()
    }

    /// A call that did not work: what Livio wrote or decided is there again to be sent once more,
    /// and what he did is heard. A look that failed is only said
    function fail(method, message) {
        console.warn("Strix assistant: " + method + ": " + message)
        root.loading = false
        if (method === "status") {
            root.away = root.status === null
            return
        }
        root.error = "That did not work: " + message
        if (method === "items" || method === "messages") root.unread = true
        if (method === "chat" || method === "confirm") {
            root.thinking = false
            const last = root.turns[root.turns.length - 1]
            if (method === "chat") {
                root.turns = root.turns.slice(0, -1)
                if (chatField.text === "") chatField.text = last.text
            } else {
                root.turns = root.turns.slice(0, -1).concat([Object.assign({}, last, { decided: undefined })])
            }
        } else if (method === "item_create") {
            const field = root.saving.kind === "note" ? noteField : todoField
            if (field.text === "") field.text = root.saving.text
        } else if (method === "item_update") {
            root.loadTodos()
        }
        if (["chat", "confirm", "item_create", "item_update", "ack", "login"].indexOf(method) >= 0) Sounds.play("error")
    }

    function refresh() {
        root.error = ""
        assistant.call("status", {}, s => {
            root.status = s
            root.away = false
            if (s.login) root.login = s.login
            if (!s.signed_in) return
            root.login = null
            if (root.view === 1) root.loadTodos()
            if (root.view === 2) root.loadNotes()
            if (root.view === 3) root.loadMessages()
        })
    }
    onViewChanged: { undo.settle(); if (root.open) root.refresh() }

    function signIn() {
        assistant.call("login", {}, r => {
            if (r && r.code) {
                root.login = r
                Quickshell.execDetached(["xdg-open", r.url_complete || r.url])
                waitSignIn.restart()
            } else {
                root.status = r
            }
        })
    }
    // The sign-in finishes in the browser; the sheet looks every few seconds until it has
    Timer {
        id: waitSignIn
        interval: 3000
        repeat: true
        running: false
        onTriggered: {
            if (root.signedIn || !root.open) { stop(); return }
            root.refresh()
        }
    }

    // ------------------------------------------------------------------ Chat
    // A message of the staff Livio answers: it goes along with his first words, and counts as read
    property var replyTo: null
    function quote(m) {
        return (root.names[m.channel] || m.channel) + ", " + root.when(m.created_at)
            + ": \u201c" + m.text + "\u201d" + (m.detail ? " (" + m.detail + ")" : "")
    }
    function reply(m) {
        root.newChat()
        root.replyTo = m
        root.view = 0
    }
    function say(text) {
        text = text.trim()
        if (text === "" || root.thinking) return
        let sent = text
        if (root.replyTo) {
            sent = "[Livio answers this message of the staff: " + root.quote(root.replyTo) + "]\n" + text
            root.ack(root.replyTo.id)
            root.replyTo = null
        }
        root.error = ""
        chatList.following = true
        root.turns = root.turns.concat([{ role: "user", text: text }])
        root.thinking = true
        const params = { text: sent }
        if (root.conversation !== "") params.conversation = root.conversation
        assistant.call("chat", params, r => root.answered(r))
    }
    function answered(r) {
        root.thinking = false
        Sounds.play("answer")
        root.conversation = r.conversation
        root.turns = root.turns.concat([{
            role: "assistant", text: r.reply, actions: r.actions || [], pending: r.pending || []
        }])
    }
    function decide(approve) {
        root.error = ""
        root.thinking = true
        // The question stays where it was, decided
        const last = root.turns[root.turns.length - 1]
        root.turns = root.turns.slice(0, -1).concat([Object.assign({}, last, { decided: approve ? "approved" : "denied" })])
        assistant.call("confirm", { conversation: root.conversation, approve: approve }, r => root.answered(r))
    }
    function newChat() {
        root.conversation = ""
        root.turns = []
        root.error = ""
        root.replyTo = null
    }

    // ------------------------------------------------------------------ To-dos and notes
    function loadTodos() {
        root.loading = root.todos.length === 0
        assistant.call("items", { kind: "todo", status: "open", limit: 100 }, r => { root.loading = root.unread = false; root.todos = r || [] })
    }
    function loadNotes() {
        root.loading = root.notes.length === 0
        assistant.call("items", { kind: "note", limit: 20 }, r => { root.loading = root.unread = false; root.notes = r || [] })
    }
    /// What is being saved, as it was typed
    property var saving: null
    function create(item, text) {
        root.error = ""
        root.saving = { kind: item.kind, text: text }
        assistant.call("item_create", item, () => {
            Sounds.play("add")
            if (item.kind === "note") root.loadNotes()
            else root.loadTodos()
        })
    }
    function addTodo(text) {
        text = text.trim()
        if (text !== "") root.create({ kind: "todo", title: text }, text)
    }
    function done(todo) {
        Sounds.play("done")
        const before = root.todos
        root.todos = root.todos.filter(t => t.key !== todo.key)
        assistant.call("item_update", { key: todo.key, status: "done" }, () => {})
        undo.offer("Done: " + undo.title(todo.title), () => {
            root.todos = before
            assistant.call("item_update", { key: todo.key, status: "open" }, () => {})
        })
    }
    function addNote(text) {
        text = text.trim()
        if (text === "") return
        const lines = text.split("\n")
        root.create({ kind: "note", title: lines[0], body: lines.slice(1).join("\n").trim() }, text)
    }

    /// A page up or down in the view shown
    function turnPage(by) {
        const list = [chatList, todoList.view, noteList, staffList][root.view]
        list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY + by * list.height * 0.8))
        chatList.following = chatList.atYEnd
    }
    /// Scrolls a list to the entry the keys went to
    function reveal(list, entry) {
        if (entry.y < list.contentY) list.contentY = entry.y
        else if (entry.y + entry.height > list.contentY + list.height) list.contentY = entry.y + entry.height - list.height
    }

    /// "2026-12-19T09:00:00Z" as "Sat 19 Dec, 10:00" in local time
    function when(iso) {
        if (!iso) return ""
        return Qt.formatDateTime(new Date(iso), "ddd d MMM, hh:mm")
    }

    Backend {
        id: assistant
        service: "assistant"
        onFailed: (method, message) => root.fail(method, message)
        // It came (back) while the sheet waits for it
        onConnectedChanged: if (connected && root.open) root.refresh()
    }

    IpcHandler {
        target: "assistant"
        function toggle(): void { if (root.open) root.open = false; else root.show() }
        function chat(): void { root.show(0) }
        function todos(): void { root.show(1) }
        function notes(): void { root.show(2) }
        function staff(): void { root.show(3) }
        function isOpen(): bool { return root.open }
    }

    Presence { id: presence; open: root.open }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-assistant"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown * 0.6)

        MouseArea { anchors.fill: parent; onClicked: root.open = false }

        Surface {
            id: sheet
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) sheet.engraveFrom(1, 0.5) }
            }
            elevation: "panel"
            opacity: presence.shown
            transform: Translate { x: Theme.space6 * (1 - presence.shown) }
            width: Math.min(440, parent.width - Theme.space8 * 2)
            anchors { top: parent.top; bottom: parent.bottom; right: parent.right; margins: Theme.space3 }

            MouseArea { anchors.fill: parent }

            Column {
                id: head
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: Theme.space5 }
                spacing: Theme.space3

                Item {
                    width: parent.width
                    height: Math.max(title.height, newButton.height)
                    Label {
                        id: title
                        anchors.verticalCenter: parent.verticalCenter
                        textStyle: "title"
                        text: "GLaDOS"
                    }
                    Button {
                        id: newButton
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: root.signedIn && root.view === 0 && root.turns.length > 0
                        variant: "quiet"
                        text: "New"
                        onClicked: root.newChat()
                    }
                }
                Segmented {
                    id: tabs
                    visible: root.signedIn
                    model: ["Chat", "To-dos", "Notes", "Staff"]
                    onActivated: index => root.view = index
                    // The buttons set the index themselves, which would end a binding written on it
                    Binding { target: tabs; property: "currentIndex"; value: root.view }
                }
                Label {
                    width: parent.width
                    visible: root.error !== ""
                    wrapMode: Text.WordWrap
                    textStyle: "caption"
                    color: Theme.error
                    text: root.error
                }
            }

            // ---------------------------------------------------------- Signed out
            Column {
                visible: root.status !== null && !root.signedIn
                anchors { top: head.bottom; left: parent.left; right: parent.right; margins: Theme.space5 }
                spacing: Theme.space4
                EmptyState {
                    width: parent.width
                    title: root.login ? "Confirm " + root.login.code + " in the browser." : "Not signed in to the homelab."
                    text: root.login ? "The page of Authelia is open; this sheet follows once you confirmed."
                                     : "Sign in once; this computer keeps the sign-in."
                    action: root.login ? "" : "Sign in"
                    onTriggered: root.signIn()
                }
            }
            // Nothing yet, or nobody there
            Label {
                visible: root.status === null && !root.away
                anchors.centerIn: parent
                textStyle: "aside"
                color: Theme.textMuted
                text: "One moment."
            }
            EmptyState {
                visible: root.away
                anchors.centerIn: parent
                width: parent.width - Theme.space5 * 2
                title: "The link to the homelab does not run."
                text: "The sheet fills by itself as soon as it does (strix-assistant)."
                action: "Try again"
                onTriggered: root.refresh()
            }

            // ---------------------------------------------------------- Chat
            Item {
                visible: root.signedIn && root.view === 0
                anchors { top: head.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space5 }

                Flickable {
                    id: chatList
                    anchors { top: parent.top; bottom: replyBar.top; left: parent.left; right: parent.right; bottomMargin: Theme.space3 }
                    contentHeight: Math.max(height, turnsColumn.implicitHeight)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    /// The newest turn is in sight. Who reads further up is not pulled down by what comes
                    property bool following: true
                    onMovementEnded: following = atYEnd
                    function toEnd() { if (following) contentY = Math.max(0, contentHeight - height) }
                    onContentHeightChanged: toEnd()
                    onHeightChanged: toEnd()

                    Column {
                        id: turnsColumn
                        // A short talk stands at the field it is written in, not a screen above it
                        y: chatList.contentHeight - implicitHeight
                        width: chatList.width
                        spacing: Theme.space3

                        Label {
                            visible: root.turns.length === 0
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textStyle: "aside"
                            color: Theme.textMuted
                            text: "Ask. Plans, to-dos, the calendar, your documents. I will try not to judge."
                        }

                        Repeater {
                            model: root.turns
                            Column {
                                id: turn
                                required property var modelData
                                required property int index
                                width: turnsColumn.width
                                spacing: Theme.space2
                                readonly property bool mine: modelData.role === "user"

                                HoverHandler { id: over }
                                Rectangle {
                                    id: bubble
                                    // An answer leaves room for the button that copies it
                                    readonly property real room: turn.width - (turn.mine ? 0 : copy.width + Theme.space1)
                                    width: Math.min(room, said.implicitWidth + Theme.space3 * 2)
                                    height: said.implicitHeight + Theme.space2 * 2
                                    anchors.right: turn.mine ? parent.right : undefined
                                    radius: Theme.radiusMd
                                    color: turn.mine ? Theme.alpha(Theme.accent, 0.16) : Theme.surfaceSunken
                                    Label {
                                        id: said
                                        x: Theme.space3
                                        y: Theme.space2
                                        width: Math.min(implicitWidth, bubble.room - Theme.space3 * 2)
                                        wrapMode: Text.WordWrap
                                        // What Livio typed stays as he typed it
                                        textFormat: turn.mine ? Text.PlainText : Text.MarkdownText
                                        textStyle: "body"
                                        color: Theme.text
                                        text: turn.modelData.text
                                        onLinkActivated: link => Quickshell.execDetached(["xdg-open", link])
                                        HoverHandler { enabled: said.hoveredLink !== ""; cursorShape: Qt.PointingHandCursor }
                                    }
                                    CopyButton {
                                        id: copy
                                        visible: !turn.mine
                                        anchors { left: parent.right; leftMargin: Theme.space1; top: parent.top }
                                        copies: turn.modelData.text
                                        near: over.hovered
                                    }
                                }
                                Repeater {
                                    model: turn.modelData.actions || []
                                    Label {
                                        required property string modelData
                                        // Under the words of the answer
                                        x: Theme.space3
                                        width: turn.width - x
                                        wrapMode: Text.WordWrap
                                        textStyle: "caption"
                                        color: Theme.textFaint
                                        text: modelData
                                    }
                                }
                                Approval {
                                    width: turn.width
                                    visible: (turn.modelData.pending || []).length > 0
                                    asker: "GLaDOS"
                                    bot: true
                                    title: (turn.modelData.pending || []).map(p => p.summary).join("\n")
                                    text: "She waits for your yes."
                                    verb: "Do it"
                                    decision: turn.modelData.decided || "pending"
                                    outcomes: ({ approved: "Approved.", denied: "Declined. Nothing changed." })
                                    onDecided: answer => root.decide(answer === "approved")
                                }
                            }
                        }

                        Row {
                            visible: root.thinking
                            spacing: Theme.space2
                            StaffMark { who: "glados"; mood: "curious"; size: 20; anchors.verticalCenter: parent.verticalCenter }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                textStyle: "caption"
                                color: Theme.textMuted
                                text: "GLaDOS is thinking …"
                            }
                        }
                    }
                }

                Row {
                    id: replyBar
                    anchors { bottom: chatField.top; left: parent.left; right: parent.right; bottomMargin: root.replyTo ? Theme.space2 : 0 }
                    height: root.replyTo ? implicitHeight : 0
                    visible: !!root.replyTo
                    spacing: Theme.space2
                    Label {
                        width: parent.width - dropReply.width - parent.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        textStyle: "caption"
                        color: Theme.textMuted
                        text: root.replyTo ? "Answer to " + root.quote(root.replyTo) : ""
                    }
                    IconButton {
                        id: dropReply
                        iconName: "x"
                        onClicked: root.replyTo = null
                        Hint { of: dropReply; text: "Do not answer it" }
                    }
                }

                TextField {
                    id: chatField
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                    placeholderText: root.thinking ? "Wait for her." : rare ? "Help us help you help us all." : "Write to GLaDOS"
                    // Now and then the Enrichment Center's thanks, once per opening
                    readonly property bool rare: Egg.chance("assistant", 8)
                    enabled: !root.thinking
                    onAccepted: { root.say(text); text = "" }
                }
            }

            // ---------------------------------------------------------- To-dos
            Item {
                visible: root.signedIn && root.view === 1
                anchors { top: head.bottom; bottom: undo.top; left: parent.left; right: parent.right; margins: Theme.space5; bottomMargin: undo.shown ? Theme.space3 : 0 }

                TextField {
                    id: todoField
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    placeholderText: "A new to-do"
                    onAccepted: { root.addTodo(text); text = "" }
                }
                TodoList {
                    id: todoList
                    anchors { top: todoField.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; topMargin: Theme.space3 }
                    todos: root.todos
                    // What is due on a day has no hour to name
                    when: iso => Due.wholeDay(iso) ? Qt.formatDate(new Date(iso), "ddd d MMM") : root.when(iso)
                    empty: root.blank || "Nothing open."
                    onTicked: todo => root.done(todo)
                }
            }

            // ---------------------------------------------------------- Notes
            Item {
                visible: root.signedIn && root.view === 2
                anchors { top: head.bottom; bottom: undo.top; left: parent.left; right: parent.right; margins: Theme.space5; bottomMargin: undo.shown ? Theme.space3 : 0 }

                TextField {
                    id: noteField
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    placeholderText: "A new note"
                    onAccepted: { root.addNote(text); text = "" }
                }
                Flickable {
                    id: noteList
                    anchors { top: noteField.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; topMargin: Theme.space3 }
                    contentHeight: noteColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: noteColumn
                        width: parent.width
                        spacing: Theme.space3
                        Label {
                            visible: root.notes.length === 0
                            textStyle: "body"
                            color: Theme.textMuted
                            text: root.blank || "No notes yet."
                        }
                        Repeater {
                            model: ScriptModel { values: root.notes; objectProp: "key" }
                            Column {
                                id: note
                                required property var modelData
                                width: noteColumn.width
                                HoverHandler { id: over }
                                Item {
                                    width: parent.width
                                    height: Math.max(title.implicitHeight, copy.height)
                                    Label {
                                        id: title
                                        anchors { left: parent.left; right: copy.left; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
                                        wrapMode: Text.WordWrap
                                        textStyle: "heading"
                                        color: Theme.text
                                        text: note.modelData.title
                                    }
                                    CopyButton {
                                        id: copy
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        copies: [note.modelData.title, note.modelData.body].filter(t => t).join("\n")
                                        near: over.hovered
                                        onActiveFocusChanged: if (activeFocus) root.reveal(noteList, note)
                                    }
                                }
                                Label {
                                    width: parent.width
                                    visible: note.modelData.body !== ""
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 4
                                    elide: Text.ElideRight
                                    textStyle: "body"
                                    color: Theme.textMuted
                                    text: note.modelData.body
                                }
                                Row {
                                    spacing: Theme.space3
                                    Label { textStyle: "caption"; color: Theme.textFaint; text: root.when(note.modelData.updated_at) }
                                    Label { textStyle: "caption"; color: Theme.textFaint; text: note.modelData.key }
                                }
                            }
                        }
                    }
                }
            }

            // ---------------------------------------------------------- Staff
            Flickable {
                id: staffList
                visible: root.signedIn && root.view === 3
                anchors { top: head.bottom; bottom: undo.top; left: parent.left; right: parent.right; margins: Theme.space5; bottomMargin: undo.shown ? Theme.space3 : 0 }
                contentHeight: staffColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: staffColumn
                    width: parent.width
                    spacing: Theme.space4
                    Label {
                        visible: root.messages.length === 0
                        textStyle: "body"
                        color: Theme.textMuted
                        text: root.blank || "Nothing new from the staff."
                    }
                    Repeater {
                        id: messageRows
                        // Only what is new is made: the others keep their place and the focus
                        model: ScriptModel { values: root.messages; objectProp: "id" }
                        Item {
                            id: message
                            required property var modelData
                            required property int index
                            function hold() { got.forceActiveFocus(Qt.TabFocusReason) }
                            width: staffColumn.width
                            height: Math.max(face.height, said.implicitHeight)
                            HoverHandler { id: over }
                            // Who wrote it, beside what it wrote
                            StaffMark {
                                id: face
                                who: message.modelData.channel
                                size: 32
                            }
                            Column {
                                id: said
                                x: face.width + Theme.space3
                                width: parent.width - x
                                spacing: Theme.space1
                                Row {
                                    spacing: Theme.space3
                                    Label {
                                        textStyle: "caption"
                                        color: message.modelData.channel === "anger" || message.modelData.channel === "turrets" ? Theme.error : Theme.textMuted
                                        text: root.names[message.modelData.channel] || message.modelData.channel
                                    }
                                    Label { textStyle: "caption"; color: Theme.textFaint; text: root.when(message.modelData.created_at) }
                                }
                                Label {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    textStyle: "body"
                                    color: Theme.text
                                    text: message.modelData.text
                                }
                                Label {
                                    width: parent.width
                                    visible: message.modelData.detail !== ""
                                    wrapMode: Text.WordWrap
                                    textStyle: "caption"
                                    color: Theme.textMuted
                                    text: message.modelData.detail
                                }
                                Row {
                                    spacing: Theme.space2
                                    Button {
                                        id: got
                                        variant: "quiet"
                                        text: "Got it"
                                        onClicked: {
                                            // With the keys it goes on at the next one
                                            const next = messageRows.itemAt(message.index + 1) || messageRows.itemAt(message.index - 1)
                                            if (visualFocus && next) next.hold()
                                            root.gotIt(message.modelData)
                                        }
                                        onActiveFocusChanged: if (activeFocus) root.reveal(staffList, message)
                                    }
                                    Button {
                                        variant: "quiet"
                                        text: "Answer"
                                        onClicked: root.reply(message.modelData)
                                        onActiveFocusChanged: if (activeFocus) root.reveal(staffList, message)
                                    }
                                    CopyButton {
                                        copies: [message.modelData.text, message.modelData.detail].filter(t => t).join("\n")
                                        near: over.hovered
                                        onActiveFocusChanged: if (activeFocus) root.reveal(staffList, message)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Brings back what was just ticked or acknowledged
            UndoLine {
                id: undo
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space5 }
                active: root.open
                field: root.view === 1 ? todoField.field : root.view === 2 ? noteField.field : null
            }
        }

        // The keys stay in the field, the pages turn all the same
        Shortcut { sequence: "PgUp"; enabled: root.open && root.signedIn; onActivated: root.turnPage(-1) }
        Shortcut { sequence: "PgDown"; enabled: root.open && root.signedIn; onActivated: root.turnPage(1) }

        WayOut {
            name: "assistant"
            open: root.open
            windows: [overlay]
            first: !root.signedIn ? null : [chatField.field, todoField.field, noteField.field, staffList][root.view]
            arrows: root.view === 3
            onAsked: root.show()
            onDismissed: root.open = false
        }
        StepBack { field: chatField.field }
        StepBack { field: todoField.field }
        StepBack { field: noteField.field }
        // What Livio answers is put away before the sheet is
        StepBack { when: root.open && root.view === 0 && !!root.replyTo; onTaken: root.replyTo = null }
    }
}
