// GLaDOS under one key (Super A): a field over the desktop, which stays as it is. One asks, the
// answer stands under it, Escape and it is gone. Everything goes through strix-assistant (Backend
// "assistant"), which holds the sign-in to the homelab and talks to her.
//
// What is asked next goes on with the same talk; Ctrl N begins another, and so does opening the
// field ten minutes after it was left. What she wants to do and may not do on her own (delete,
// unlink) waits as an Approval under her answer. Ctrl Return goes on in the Strix app, where every
// talk is kept, with the to-dos, the notes and the messages of the staff. Closed while she still
// thinks, her answer comes as a message, and a click on it opens the field again. Signed out, the
// field offers the sign-in: the code shows here and the browser opens.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    /// The Strix app: a talk goes on there, and what an answer names opens there
    required property StrixApp app

    property bool open: false
    property var status: null
    readonly property bool signedIn: root.status !== null && root.status.signed_in === true
    /// The service did not answer: nobody to ask
    property bool away: false
    property var login: null
    property string error: ""

    property string conversation: ""
    /// The talk, oldest first: { ask, reply, actions, pending, decided }. Without a reply it is the
    /// question she is at; without a question it is what followed on Livio's yes or no
    property var talk: []
    readonly property var last: root.talk.length > 0 ? root.talk[root.talk.length - 1] : null
    property bool thinking: false
    /// She waits for his yes
    readonly property bool asks: !root.thinking && root.last !== null && (root.last.pending || []).length > 0 && !root.last.decided
    /// When the field was closed
    property double left: 0

    function show() {
        if (!root.thinking && !root.asks && Date.now() - root.left > 600000) root.fresh()
        root.open = true
        // Her answer is read here now, not in the message about it
        for (const n of Notifs.list.slice()) if (n.hints && n.hints["x-strix-answer"]) n.dismiss()
        root.refresh()
    }
    onOpenChanged: if (!root.open) root.left = Date.now()

    function fresh() {
        if (root.thinking) return
        root.conversation = ""
        root.talk = []
        root.error = ""
    }

    function refresh() {
        assistant.call("status", {}, s => {
            root.status = s
            root.away = false
            root.login = s.signed_in ? null : s.login || root.login
        })
    }
    function signIn() {
        root.error = ""
        assistant.call("login", {}, r => {
            if (r && r.code) {
                root.login = r
                Quickshell.execDetached(["xdg-open", r.url_complete || r.url])
            } else {
                root.status = r
            }
        })
    }
    // The sign-in finishes in the browser; the field looks every few seconds until it has
    Timer {
        interval: 3000
        repeat: true
        running: root.open && root.login !== null && !root.signedIn
        onTriggered: root.refresh()
    }

    // ------------------------------------------------------------------ Asking
    /// Sends a question; false while it cannot be sent, and it stays in the field
    function say(text) {
        text = text.trim()
        if (text === "" || root.thinking || !root.signedIn) return false
        root.error = ""
        root.talk = root.talk.concat([{ ask: text }])
        root.thinking = true
        const params = { text: text }
        if (root.conversation !== "") params.conversation = root.conversation
        assistant.call("chat", params, r => root.answered(r))
        return true
    }
    function answered(r) {
        const open = root.last && root.last.reply === undefined
        root.thinking = false
        root.conversation = r.conversation
        const entry = { ask: open ? root.last.ask : "", reply: r.reply || "", actions: r.actions || [], pending: r.pending || [] }
        root.talk = (open ? root.talk.slice(0, -1) : root.talk).concat([entry])
        if (root.open) Sounds.play("answer")
        else root.tell(root.asks ? entry.pending.map(p => p.summary).join("\n") : entry.reply)
    }
    function decide(approve) {
        root.error = ""
        // The question stays where it was, decided
        root.talk = root.talk.slice(0, -1).concat([Object.assign({}, root.last, { decided: approve ? "approved" : "denied" })])
        root.thinking = true
        assistant.call("confirm", { conversation: root.conversation, approve: approve }, r => root.answered(r))
    }
    /// A call that did not work: what Livio wrote or decided is there again to be sent once more
    function fail(method, message) {
        console.warn("Strix assistant: " + method + ": " + message)
        if (method === "status") {
            root.away = root.status === null
            return
        }
        root.error = "That did not work: " + message
        if (method === "chat") {
            const lost = root.last ? root.last.ask : ""
            root.talk = root.talk.slice(0, -1)
            if (input.text === "") input.text = lost
        } else if (method === "confirm") {
            root.talk = root.talk.slice(0, -1).concat([Object.assign({}, root.last, { decided: undefined })])
        }
        root.thinking = false
        if (root.open) Sounds.play("error")
        else root.tell(root.error)
    }

    /// Says it as a message of hers, since the field is closed
    function tell(words) {
        const plain = words.replace(/\*\*|`|^#+ /gm, "").replace(/\n\s*\n/g, "\n").trim()
        note.running = false
        note.command = ["notify-send", "--app-name=GLaDOS", "--hint=string:x-strix-staff:glados",
            "--hint=string:x-strix-answer:yes", "--action=default=Open", "--", "GLaDOS",
            plain.length > 240 ? plain.slice(0, 238) + " …" : plain]
        note.running = true
    }
    Process {
        id: note
        stdout: StdioCollector { onStreamFinished: if (text.trim() === "default") root.show() }
    }

    // ------------------------------------------------------------------ Into the Strix app
    function goOn() {
        if (root.conversation === "" || root.thinking || root.asks) return
        root.open = false
        root.app.resume(root.conversation)
    }
    function follow(link) {
        root.open = false
        if (/^(https?|mailto):/.test(link)) { Quickshell.execDetached(["xdg-open", link]); return }
        root.app.start("")
        root.app.follow(link)
    }

    Backend {
        id: assistant
        service: "assistant"
        onFailed: (method, message) => root.fail(method, message)
        // It came (back) while the field waits for it
        onConnectedChanged: if (connected && root.open) root.refresh()
    }

    IpcHandler {
        target: "assistant"
        function toggle(): void { if (root.open) root.open = false; else root.show() }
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
        // No veil over the desktop: the question is often about what stands there
        color: "transparent"

        MouseArea { anchors.fill: parent; onClicked: root.open = false }

        Surface {
            id: board
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) board.engraveFrom(0.5, 0) }
            }
            elevation: "panel"
            inset: Theme.space2
            // Opens where Search does, in the same way
            opacity: presence.shown
            scale: 0.97 + 0.03 * presence.shown
            transformOrigin: Item.Top
            transform: Translate { y: -Theme.space2 * (1 - presence.shown) }
            width: Math.min(640, parent.width - 2 * Theme.space6)
            height: column.implicitHeight + 2 * Theme.space2
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: parent.height * 0.14 }

            MouseArea { anchors.fill: parent }

            Column {
                id: column
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space2 }
                spacing: Theme.space2

                Item {
                    width: parent.width
                    height: Theme.control
                    StaffMark {
                        id: face
                        who: "glados"
                        mood: root.thinking ? "curious" : Staff.mood("glados")
                        size: Theme.control
                    }
                    TextField {
                        id: input
                        x: face.width + Theme.space2
                        width: parent.width - x
                        placeholderText: root.talk.length > 0 ? "Anything else?" : rare ? "Help us help you help us all." : "Ask GLaDOS"
                        // Now and then the Enrichment Center's thanks
                        readonly property bool rare: Egg.chance("assistant", 8)
                        KeyCaps { keys: "Esc" }
                        onAccepted: if (root.say(text)) text = ""
                    }
                }

                // Nobody there, or not signed in
                Item {
                    visible: root.away || (root.status !== null && !root.signedIn)
                    width: parent.width
                    height: visible ? Math.max(lines.implicitHeight, act.height) + 2 * Theme.space2 : 0
                    Column {
                        id: lines
                        anchors { left: parent.left; leftMargin: Theme.space2; right: act.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: root.away ? "The link to the homelab does not run."
                                : root.login ? "Confirm " + root.login.code + " in the browser." : "Not signed in to the homelab."
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            textStyle: "caption"
                            color: Theme.textMuted
                            text: root.away ? "The field is ready as soon as it does."
                                : root.login ? "The page of Authelia is open. This goes on by itself once you confirmed." : "Sign in once; this computer keeps the sign-in."
                        }
                    }
                    Button {
                        id: act
                        anchors { right: parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter }
                        variant: root.away || root.login ? "default" : "primary"
                        text: root.away ? "Try again" : root.login ? "Open it again" : "Sign in"
                        onClicked: if (root.away) root.refresh(); else root.signIn()
                    }
                }

                // The talk. Seen is what was asked last with its answer, up to half of the screen;
                // what came before stands above it and is scrolled to
                Item {
                    id: room
                    /// Where in the talk the last question stands
                    property real from: 0
                    readonly property real full: Math.min(turns.implicitHeight - from, overlay.height * 0.5)
                    visible: root.talk.length > 0
                    width: parent.width
                    height: full
                    Behavior on height {
                        enabled: presence.shown === 1 && room.visible
                        NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    }
                    clip: true

                    Flickable {
                        id: flick
                        width: parent.width
                        height: room.full
                        contentHeight: turns.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        // Its answer is read from the beginning. What followed on a yes or no
                        // belongs to the question before
                        function toLast() {
                            let n = root.talk.length - 1
                            while (n > 0 && root.talk[n].ask === "") n--
                            const at = exchanges.itemAt(n)
                            room.from = at && n > 0 ? at.y - turns.topPadding : 0
                            contentY = room.from
                        }
                        onContentHeightChanged: Qt.callLater(toLast)

                        Column {
                            id: turns
                            x: Theme.space2
                            width: flick.width - 2 * x
                            topPadding: Theme.space1
                            bottomPadding: Theme.space2
                            spacing: Theme.space4

                            Repeater {
                                id: exchanges
                                model: root.talk
                                Column {
                                    id: turn
                                    required property var modelData
                                    width: turns.width
                                    spacing: Theme.space2

                                    HoverHandler { id: over }
                                    Label {
                                        visible: text !== ""
                                        width: parent.width
                                        wrapMode: Text.WordWrap
                                        // What Livio typed stays as he typed it
                                        textFormat: Text.PlainText
                                        textStyle: "caption"
                                        color: Theme.textMuted
                                        text: turn.modelData.ask
                                    }
                                    Item {
                                        visible: (turn.modelData.reply || "") !== ""
                                        width: parent.width
                                        height: said.implicitHeight
                                        StrixAppText {
                                            id: said
                                            // Room for the button that copies it
                                            width: parent.width - copy.width - Theme.space1
                                            source: turn.modelData.reply || ""
                                            onFollowed: link => root.follow(link)
                                        }
                                        CopyButton {
                                            id: copy
                                            anchors { right: parent.right; top: parent.top }
                                            focusPolicy: Qt.NoFocus
                                            copies: turn.modelData.reply || ""
                                            near: over.hovered
                                        }
                                    }
                                    // What she did for it, in small print
                                    Flow {
                                        visible: (turn.modelData.actions || []).length > 0
                                        width: parent.width
                                        spacing: Theme.space3
                                        Repeater {
                                            model: turn.modelData.actions || []
                                            Label {
                                                required property var modelData
                                                width: Math.min(implicitWidth, turn.width)
                                                wrapMode: Text.WordWrap
                                                textStyle: "caption"
                                                color: Theme.textFaint
                                                text: typeof modelData === "string" ? modelData : modelData.summary || modelData.tool || ""
                                            }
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
                                Dot { live: true; anchors.verticalCenter: parent.verticalCenter }
                                Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "caption"; color: Theme.textMuted; text: "GLaDOS is thinking …" }
                            }
                        }
                    }
                    FadeEdge { flick: flick; rest: room.from }
                }

                Label {
                    visible: root.error !== ""
                    x: Theme.space2
                    width: parent.width - 2 * x
                    wrapMode: Text.WordWrap
                    textStyle: "caption"
                    color: Theme.error
                    text: root.error
                }

                Row {
                    visible: root.conversation !== "" && !root.thinking && !root.asks
                    spacing: Theme.space1
                    Repeater {
                        model: [
                            { text: "Go on in Strix", icon: "arrow-up-right", keys: "Ctrl Return", run: () => root.goOn() },
                            { text: "New question", icon: "plus", keys: "Ctrl N", run: () => root.fresh() }
                        ]
                        Button {
                            id: foot
                            required property var modelData
                            variant: "quiet"
                            // The keys stay with the field
                            focusPolicy: Qt.NoFocus
                            iconName: modelData.icon
                            text: modelData.text
                            leftPadding: Theme.space2
                            rightPadding: caps.width + 2 * Theme.space2
                            KeyCaps { id: caps; keys: foot.modelData.keys; anchors { right: parent.right; rightMargin: Theme.space2; verticalCenter: parent.verticalCenter } }
                            onClicked: modelData.run()
                        }
                    }
                }
            }
        }

        // The field takes these before a Shortcut hears of them
        Connections {
            target: input.field.Keys
            function onPressed(event) {
                const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                if (enter && event.modifiers === Qt.ControlModifier) root.goOn()
                else if (event.key === Qt.Key_N && event.modifiers === Qt.ControlModifier) root.fresh()
                else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)
                    flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + (event.key === Qt.Key_PageDown ? 0.8 : -0.8) * flick.height))
                else return
                event.accepted = true
            }
        }
        WayOut {
            name: "assistant"
            open: root.open
            windows: [overlay]
            first: input.field
            onAsked: root.show()
            onDismissed: root.open = false
        }
        StepBack { field: input.field }
    }
}
