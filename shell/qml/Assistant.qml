// The sidebar of GLaDOS (Super A): a sheet at the right edge over the dimmed desktop with three
// views, Chat, To-dos, Notes and Staff. Everything goes through strix-assistant (Backend "assistant"),
// which holds the sign-in to the homelab and talks to GLaDOS and the backend of the Strix app.
//
// Chat: one conversation at a time, "New" starts another. What GLaDOS wants to do and may not do
// on her own (delete, unlink) waits as an Approval under her answer. To-dos: the open ones, a tick
// closes one, the field adds one. Notes: the newest twenty, the field adds one (first line the
// title); a to-do one of the staff filed says so. Staff: the messages of GLaDOS, the cores and the
// turrets not acknowledged yet, each beside the face of who wrote it (StaffMark), "Got it"
// acknowledges one, "Answer" opens a new chat with the message as its context. Signed out, the sheet offers the sign-in: the code shows here and the browser opens.
// Esc puts away the message that is answered, then closes the sheet, as a click beside it does.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    /// 0 Chat, 1 To-dos, 2 Notes, 3 Staff
    property int view: 0
    property var status: null
    readonly property bool signedIn: root.status !== null && root.status.signed_in === true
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
        assistant.call("messages", { limit: 50 }, r => {
            root.messages = (r || []).filter(m => !m.acked_at)
            Staff.waiting = root.messages
        })
    }
    function ack(id) {
        root.messages = root.messages.filter(m => m.id !== id)
        Staff.acknowledged(id)
        assistant.call("ack", { id: id }, () => {})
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

    function fail(method, message) {
        root.thinking = false
        root.error = message
        console.warn("Strix assistant: " + method + ": " + message)
    }

    function refresh() {
        root.error = ""
        assistant.call("status", {}, s => {
            root.status = s
            if (s.login) root.login = s.login
            if (!s.signed_in) return
            root.login = null
            if (root.view === 1) root.loadTodos()
            if (root.view === 2) root.loadNotes()
            if (root.view === 3) root.loadMessages()
        })
    }
    onViewChanged: if (root.open) root.refresh()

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
        chatField.field.forceActiveFocus()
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
        root.turns = root.turns.concat([{ role: "user", text: text }])
        root.thinking = true
        const params = { text: sent }
        if (root.conversation !== "") params.conversation = root.conversation
        assistant.call("chat", params, r => root.answered(r))
    }
    function answered(r) {
        root.thinking = false
        root.conversation = r.conversation
        root.turns = root.turns.concat([{
            role: "assistant", text: r.reply, actions: r.actions || [], pending: r.pending || []
        }])
    }
    function decide(approve) {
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
        assistant.call("items", { kind: "todo", status: "open", limit: 100 }, r => root.todos = r || [])
    }
    function loadNotes() {
        assistant.call("items", { kind: "note", limit: 20 }, r => root.notes = r || [])
    }
    function addTodo(text) {
        text = text.trim()
        if (text === "") return
        assistant.call("item_create", { kind: "todo", title: text }, () => root.loadTodos())
    }
    function done(key) {
        Sounds.play("done")
        root.todos = root.todos.filter(t => t.key !== key)
        assistant.call("item_update", { key: key, status: "done" }, () => {})
    }
    function addNote(text) {
        text = text.trim()
        if (text === "") return
        const lines = text.split("\n")
        assistant.call("item_create", { kind: "note", title: lines[0], body: lines.slice(1).join("\n").trim() }, () => root.loadNotes())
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
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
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
                        color: Theme.accentText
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
                    width: parent.width
                    visible: root.signedIn
                    model: ["Chat", "To-dos", "Notes", "Staff"]
                    currentIndex: root.view
                    onActivated: index => root.view = index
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
            Label {
                visible: root.status === null
                anchors.centerIn: parent
                width: parent.width - Theme.space5 * 2
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textStyle: "body"
                color: Theme.textMuted
                text: "strix-assistant does not answer. Is the user service running?"
            }

            // ---------------------------------------------------------- Chat
            Item {
                visible: root.signedIn && root.view === 0
                anchors { top: head.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space5 }

                Flickable {
                    id: chatList
                    anchors { top: parent.top; bottom: replyBar.top; left: parent.left; right: parent.right; bottomMargin: Theme.space3 }
                    contentHeight: turnsColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    onContentHeightChanged: contentY = Math.max(0, contentHeight - height)

                    Column {
                        id: turnsColumn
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

                                Rectangle {
                                    width: Math.min(turn.width, said.implicitWidth + Theme.space3 * 2)
                                    height: said.implicitHeight + Theme.space2 * 2
                                    anchors.right: turn.mine ? parent.right : undefined
                                    radius: Theme.radiusMd
                                    color: turn.mine ? Theme.alpha(Theme.accent, 0.16) : Theme.surfaceSunken
                                    Label {
                                        id: said
                                        x: Theme.space3
                                        y: Theme.space2
                                        width: Math.min(implicitWidth, turn.width - Theme.space3 * 2)
                                        wrapMode: Text.WordWrap
                                        textFormat: Text.MarkdownText
                                        textStyle: "body"
                                        color: Theme.text
                                        text: turn.modelData.text
                                        onLinkActivated: link => Quickshell.execDetached(["xdg-open", link])
                                    }
                                }
                                Repeater {
                                    model: turn.modelData.actions || []
                                    Label {
                                        required property string modelData
                                        width: turn.width
                                        wrapMode: Text.WordWrap
                                        textStyle: "caption"
                                        color: Theme.textFaint
                                        text: "· " + modelData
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
                anchors { top: head.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space5 }

                TextField {
                    id: todoField
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    placeholderText: "A new to-do"
                    onAccepted: { root.addTodo(text); text = "" }
                }
                Flickable {
                    anchors { top: todoField.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; topMargin: Theme.space3 }
                    contentHeight: todoColumn.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: todoColumn
                        width: parent.width
                        spacing: Theme.space2
                        Label {
                            visible: root.todos.length === 0
                            textStyle: "body"
                            color: Theme.textMuted
                            text: "Nothing open."
                        }
                        Repeater {
                            model: root.todos
                            Row {
                                id: todo
                                required property var modelData
                                width: todoColumn.width
                                spacing: Theme.space2
                                CheckBox {
                                    anchors.verticalCenter: parent.verticalCenter
                                    onToggled: if (checked) root.done(todo.modelData.key)
                                }
                                Column {
                                    width: todo.width - Theme.icon - Theme.space2
                                    Label {
                                        width: parent.width
                                        wrapMode: Text.WordWrap
                                        textStyle: "body"
                                        color: Theme.text
                                        text: todo.modelData.title
                                    }
                                    Label {
                                        visible: text !== ""
                                        textStyle: "caption"
                                        color: Theme.textFaint
                                        text: [todo.modelData.due ? "due " + root.when(todo.modelData.due) : "",
                                               todo.modelData.list || "", todo.modelData.key].filter(s => s).join(" · ")
                                    }
                                    // One of the staff filed it
                                    StaffByline { who: Staff.writer(todo.modelData.created_by || "") }
                                }
                            }
                        }
                    }
                }
            }

            // ---------------------------------------------------------- Notes
            Item {
                visible: root.signedIn && root.view === 2
                anchors { top: head.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space5 }

                TextField {
                    id: noteField
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    placeholderText: "A new note"
                    onAccepted: { root.addNote(text); text = "" }
                }
                Flickable {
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
                            text: "No notes yet."
                        }
                        Repeater {
                            model: root.notes
                            Column {
                                id: note
                                required property var modelData
                                width: noteColumn.width
                                Label {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    textStyle: "heading"
                                    color: Theme.text
                                    text: note.modelData.title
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
                                Label {
                                    textStyle: "caption"
                                    color: Theme.textFaint
                                    text: note.modelData.key + " · " + root.when(note.modelData.updated_at)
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
                anchors { top: head.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.space5 }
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
                        text: "Nothing new from the staff."
                    }
                    Repeater {
                        model: root.messages
                        Item {
                            id: message
                            required property var modelData
                            width: staffColumn.width
                            height: Math.max(face.height, said.implicitHeight)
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
                                Label {
                                    textStyle: "caption"
                                    color: message.modelData.channel === "anger" || message.modelData.channel === "turrets" ? Theme.error : Theme.accentText
                                    text: (root.names[message.modelData.channel] || message.modelData.channel) + " · " + root.when(message.modelData.created_at)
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
                                        variant: "quiet"
                                        text: "Got it"
                                        onClicked: root.ack(message.modelData.id)
                                    }
                                    Button {
                                        variant: "quiet"
                                        text: "Answer"
                                        onClicked: root.reply(message.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        WayOut {
            name: "assistant"
            open: root.open
            windows: [overlay]
            first: !root.signedIn ? null : [chatField.field, todoField.field, noteField.field, staffList][root.view]
            onAsked: root.show()
            onDismissed: root.open = false
        }
        // What Livio answers is put away before the sheet is
        StepBack { when: root.open && root.view === 0 && !!root.replyTo; onTaken: root.replyTo = null }
    }
}
