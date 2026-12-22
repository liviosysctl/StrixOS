// GLaDOS in the Strix app: the conversations at the left, the one that is open beside them. What
// she wants to do and may not do on her own waits as an Approval under her answer. The same
// conversations as in the field of Super A (Assistant), which hands its talk over, and on the phone.
import QtQuick
import Strix

Item {
    id: root

    property var app
    property bool shown: false
    /// What Page Up and Page Down turn
    readonly property Item scroller: flick
    readonly property var store: app ? app.store : null
    property var talks: []
    property string talk: ""
    /// { role, text, actions, pending, decided }
    property var turns: []
    property bool thinking: false
    property var replyTo: null

    /// It is seen and knows where to ask
    readonly property bool live: shown && store !== null
    onLiveChanged: if (live) { load(); takeUp(); if (!app.walking) field.field.forceActiveFocus() }
    /// The talk that was begun elsewhere and goes on here
    readonly property string wanted: app ? app.talk : ""
    onWantedChanged: Qt.callLater(root.takeUp)
    function takeUp() {
        if (!root.live || root.wanted === "") return
        const id = root.wanted
        root.app.talk = ""
        root.replyTo = null
        root.open(id)
    }
    function load() { root.store.call("conversations", {}, r => root.talks = r || []) }
    function open(id) {
        root.talk = id
        root.turns = []
        root.store.call("transcript", { id: id }, r => {
            if (root.talk !== id) return
            const list = Array.isArray(r) ? r : (r && (r.turns || r.messages)) || []
            root.turns = list.map(t => ({ role: t.role === "user" ? "user" : "assistant", text: String(t.text || t.content || ""), actions: t.actions || [], pending: [] })).filter(t => t.text !== "")
        })
    }
    function fresh() { root.talk = ""; root.turns = []; root.replyTo = null; field.field.forceActiveFocus() }
    Connections { target: root.app || null; function onAnswered(message) { root.fresh(); root.replyTo = message } }
    Connections { target: root.store; function onFailed(method, message) { if (method === "chat" || method === "confirm") { root.thinking = false; root.turns = root.turns.concat([{ role: "error", text: message }]) } } }

    function say(text) {
        text = text.trim()
        if (text === "" || root.thinking) return
        let sent = text
        const m = root.replyTo
        if (m) {
            sent = "[Livio answers this message of the staff: " + (Staff.names[m.channel] || m.channel) + ", " + root.store.when(m.created_at, true) + ": “" + m.text + "”" + (m.detail ? " (" + m.detail + ")" : "") + "]\n" + text
            root.store.ack(m.id)
            root.replyTo = null
        }
        root.turns = root.turns.concat([{ role: "user", text: text }])
        root.thinking = true
        const ask = { text: sent }
        if (root.talk !== "") ask.conversation = root.talk
        root.store.call("chat", ask, r => root.answered(r))
    }
    function answered(r) {
        root.thinking = false
        const first = root.talk === ""
        root.talk = r.conversation
        root.turns = root.turns.concat([{ role: "assistant", text: r.reply, actions: r.actions || [], pending: r.pending || [] }])
        if (first) root.load()
        // She may have changed what the other parts show
        root.store.refresh()
    }
    function decide(approve) {
        root.thinking = true
        const last = root.turns[root.turns.length - 1]
        root.turns = root.turns.slice(0, -1).concat([Object.assign({}, last, { decided: approve ? "approved" : "denied" })])
        root.store.call("confirm", { conversation: root.talk, approve: approve }, r => root.answered(r))
    }

    Surface {
        id: list
        width: Math.max(200, Math.min(270, parent.width * 0.26))
        height: parent.height
        elevation: "none"
        inset: Theme.space2
        Button { id: add; x: list.inset; y: list.inset; width: parent.width - 2 * x; iconName: "plus"; text: "New conversation"; onClicked: root.fresh() }
        ListView {
            // The arrows go from row to row by the window (StrixAppWindow)
            keyNavigationEnabled: false
            anchors { left: parent.left; right: parent.right; top: add.bottom; bottom: parent.bottom; margins: list.inset }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2
            model: root.talks
            delegate: ListRow { required property var modelData; width: ListView.view.width; text: modelData.title || "Without a name"; detail: root.store.ago(modelData.updated_at); selected: root.talk === modelData.id; onClicked: root.open(modelData.id) }
        }
    }
    Surface {
        anchors { left: list.right; leftMargin: Theme.space3; right: parent.right; top: parent.top; bottom: parent.bottom }
        elevation: "none"
        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: quote.top; margins: Theme.space4 }
            contentHeight: talk.implicitHeight
            onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: talk
                width: Math.min(flick.width, 680)
                x: (flick.width - width) / 2
                spacing: Theme.space4
                Column {
                    visible: root.turns.length === 0 && root.talk === ""
                    width: parent.width
                    topPadding: Theme.space7
                    spacing: Theme.space3
                    StaffMark { who: "glados"; size: 56; anchors.horizontalCenter: parent.horizontalCenter }
                    Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; textStyle: "aside"; color: Theme.textMuted; text: "Ask. Plans, to-dos, the calendar, your documents. I will try not to judge." }
                }
                Repeater {
                    model: root.turns
                    Item {
                        id: turn
                        required property var modelData
                        readonly property bool mine: modelData.role === "user"
                        width: talk.width
                        implicitHeight: words.implicitHeight
                        height: implicitHeight
                        StaffMark { visible: turn.modelData.role === "assistant"; who: "glados"; size: 26 }
                        Column {
                            id: words
                            x: turn.mine ? turn.width * 0.2 : 26 + Theme.space3
                            width: turn.width - x
                            spacing: Theme.space2
                            Rectangle {
                                visible: turn.mine
                                anchors.right: parent.right
                                width: Math.min(parent.width, own.implicitWidth + 2 * Theme.space3)
                                height: own.implicitHeight + 2 * Theme.space2
                                radius: Theme.radiusMd
                                color: Theme.accentSoft
                                Label { id: own; x: Theme.space3; y: Theme.space2; width: Math.min(implicitWidth, words.width - 2 * x); wrapMode: Text.WordWrap; text: turn.mine ? turn.modelData.text : "" }
                            }
                            StrixAppText { visible: turn.modelData.role === "assistant"; width: parent.width; source: visible ? turn.modelData.text : ""; onFollowed: link => root.app.follow(link) }
                            Label { visible: turn.modelData.role === "error"; width: parent.width; wrapMode: Text.WordWrap; color: Theme.error; text: turn.modelData.text }
                            Repeater { model: turn.modelData.actions || []; Label { required property var modelData; width: words.width; wrapMode: Text.WordWrap; textStyle: "caption"; color: Theme.textFaint; text: typeof modelData === "string" ? modelData : modelData.summary || modelData.tool || "" } }
                            Approval {
                                visible: (turn.modelData.pending || []).length > 0
                                width: Math.min(parent.width, 520)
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
                }
                Row {
                    visible: root.thinking
                    spacing: Theme.space3
                    StaffMark { who: "glados"; mood: "curious"; size: 26; anchors.verticalCenter: parent.verticalCenter }
                    Label { anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; text: "GLaDOS is thinking …" }
                }
            }
        }
        Item {
            id: quote
            anchors { left: parent.left; right: parent.right; bottom: field.top; leftMargin: Theme.space4; rightMargin: Theme.space4; bottomMargin: visible ? Theme.space2 : 0 }
            visible: root.replyTo !== null
            height: visible ? Theme.control : 0
            Label { anchors { left: parent.left; right: drop.left; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; textStyle: "caption"; color: Theme.textMuted; text: root.replyTo ? "Answer to " + (Staff.names[root.replyTo.channel] || "") + ": " + root.replyTo.text : "" }
            IconButton { id: drop; anchors { right: parent.right; verticalCenter: parent.verticalCenter } iconName: "x"; Accessible.name: "Do not answer"; onClicked: root.replyTo = null }
        }
        TextField { id: field; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.space4 } placeholderText: root.thinking ? "Wait for her." : "Write to GLaDOS"; enabled: !root.thinking; onAccepted: { root.say(text); text = "" } }
    }
}
