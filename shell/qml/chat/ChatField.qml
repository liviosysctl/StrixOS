// The field: what Livio writes, what goes with it, and to the right of it the one button. It grows
// with the words. Everything typed belongs to the talk (ChatSession) and is still there when one
// comes back to it.
import QtQuick
import Quickshell.Io
import Strix
import ".."

FocusScope {
    id: root

    required property var app
    required property var session
    readonly property var store: root.app.store
    property string hint: "Write a message"
    /// The remarks stand here, since there is no margin
    property bool listed: false
    /// The remark that has just been made and is written here
    property int writing: -1
    /// How far the words may grow before they scroll
    property real most: 240
    readonly property bool typing: words.activeFocus
    readonly property var paused: root.store.staff.filter(s => s.state === "paused" && root.session.who.indexOf(s.id) >= 0)
    /// It went out
    signal said()
    /// Up in an empty field
    signal last()
    /// Copy, with nothing marked in the field
    signal copied()
    signal remarked()
    /// To the beginning (-1) or the end (1) of the talk, when the cursor is there in the field already
    signal far(int way)

    onSessionChanged: Qt.callLater(() => words.cursorPosition = words.length)

    function take() { words.forceActiveFocus() }
    function type(letters) { root.take(); words.insert(words.cursorPosition, letters) }
    function paste() { root.take(); kinds.running = true }
    function say() { if (root.store.place === "here" && root.session.say()) root.said() }
    implicitHeight: all.implicitHeight

    Column {
        id: all
        width: parent.width
        spacing: Theme.space2
        Repeater { model: root.paused; ChatPause { required property var modelData; width: all.width; one: modelData; onGoOn: root.store.link.ask("staff_continue", { id: modelData.id }, null, root.store.complain) } }
        ChatNote { width: parent.width; store: root.store }

        // look: plate because it is the field one writes into
        Rectangle {
            id: well
            width: parent.width
            height: inside.implicitHeight + Theme.space3 + Theme.space2
            radius: Theme.radiusMd + Theme.space2
            color: Theme.alpha(Theme.surfaceSunken, 0.6)
            border { width: Theme.lineHair; color: words.activeFocus ? Theme.textMuted : Theme.borderStrong }
            // look: pointer because it only leads into the words, which Tab does as well
            TapHandler { onTapped: root.take() }

            Column {
                id: inside
                x: Theme.space2
                y: Theme.space3
                width: parent.width - 2 * x
                spacing: Theme.space2

                ChatAttached { id: attached; width: parent.width; session: root.session; listed: root.listed; writing: root.writing; onTaken: root.remarked(); onDone: root.take() }
                Rectangle { visible: attached.visible; x: Theme.space2; width: parent.width - 2 * x; height: Theme.lineHair; color: Theme.border }
                Flickable {
                    id: scroll
                    x: Theme.space2
                    width: parent.width - 2 * x
                    height: Math.min(root.most, words.height)
                    contentHeight: words.height
                    clip: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    ChatWords {
                        id: words
                        width: scroll.width
                        height: Math.max(22, implicitHeight)
                        focus: true
                        hint: root.hint
                        Accessible.name: root.hint
                        onTextChanged: if (root.session.typed !== text) root.session.typed = text
                        onSent: root.say()
                        onCursorRectangleChanged: {
                            const r = cursorRectangle
                            if (r.y < scroll.contentY) scroll.contentY = r.y
                            else if (r.y + r.height > scroll.contentY + scroll.height) scroll.contentY = r.y + r.height - scroll.height
                        }
                        first: event => {
                            if (offer.key(event)) return true
                            if (event.key === Qt.Key_Up && words.length === 0 && event.modifiers === Qt.NoModifier) { root.last(); return true }
                            if (event.matches(StandardKey.MoveToStartOfDocument) && words.cursorPosition === 0) { root.far(-1); return true }
                            if (event.matches(StandardKey.MoveToEndOfDocument) && words.cursorPosition === words.length) { root.far(1); return true }
                            if (event.matches(StandardKey.Copy) && words.selectedText === "") { root.copied(); return true }
                            if (event.matches(StandardKey.Paste)) { root.paste(); return true }
                            return false
                        }
                    }
                }
                // What is typed belongs to the talk; another talk brings its own words
                Binding { target: words; property: "text"; value: root.session.typed }

                Item {
                    width: parent.width
                    height: Theme.control
                    Row {
                        ChatAct { iconName: "plus"; says: "Add files"; keys: "Ctrl O"; onClicked: root.app.choose() }
                        ChatAct { iconName: "app-window"; says: "Send the window behind this one"; keys: "Ctrl Shift O"; onClicked: root.app.windowPicture() }
                        ChatAct { iconName: "mic"; says: root.app.listening ? "Stop listening" : "Dictate"; keys: "Ctrl D"; checked: root.app.listening; onClicked: root.app.dictate() }
                        Label { visible: root.app.listening; height: Theme.control; leftPadding: Theme.space1; color: Theme.textMuted; text: "Listening" }
                    }
                    Row {
                        anchors.right: parent.right
                        spacing: Theme.space1
                        Label {
                            visible: root.session.remarks.count > 0 && root.width > 420
                            height: Theme.control
                            rightPadding: Theme.space2
                            color: Theme.accentText
                            text: root.session.remarks.count === 1 ? "1 remark goes with it" : root.session.remarks.count + " remarks go with it"
                        }
                        Button { id: model; variant: "quiet"; text: ({ auto: "Automatic", small: "Small", large: "Large" })[root.session.model] || root.session.model; Accessible.name: "Model: " + text; onClicked: models.popup(model, 0, -models.implicitHeight - Theme.space1) }
                        ChatAct { visible: root.session.busy && root.session.ready; iconName: "square"; says: "Stop the answer"; keys: "Ctrl ."; onClicked: root.session.stop() }
                        Button {
                            id: go
                            readonly property bool stops: root.session.busy && !root.session.ready
                            variant: "primary"
                            leftPadding: (Theme.control - Theme.icon) / 2
                            iconName: go.stops ? "square" : "arrow-up"
                            enabled: go.stops || root.session.ready && root.store.place === "here"
                            Accessible.name: go.stops ? "Stop the answer" : "Send"
                            onClicked: if (go.stops) root.session.stop(); else root.say()
                            Hint { of: go; text: go.stops ? "Stop the answer" : "Send"; keys: go.stops ? "Ctrl ." : "Enter" }
                        }
                    }
                }
            }
        }
    }
    ChatOffer { id: offer; width: Math.min(root.width, 520); y: well.y - height - Theme.space1; store: root.store; words: words; who: root.session.who; onManage: { root.session.typed = ""; root.app.beside = { kind: "commands" } } }

    component Model: MenuItem {
        property string model
        readonly property bool on: root.session.model === model
        iconName: on ? "check" : ""
        leftPadding: on ? Theme.space2 : 2 * Theme.space2 + Theme.icon
        onTriggered: root.app.setModel(root.session, model)
    }
    ChatPop {
        id: models
        Model { model: "auto"; text: "Automatic" }
        Model { model: "small"; text: "Small" }
        Model { model: "large"; text: "Large" }
    }

    // A picture or a file from the clipboard goes with the message, words go into the field
    Process {
        id: kinds
        command: ["wl-paste", "--list-types"]
        stdout: StdioCollector {
            onStreamFinished: {
                const types = text.split("\n")
                // Files are links and words at once; a table copied from a sheet is words and a picture
                if (types.indexOf("text/uri-list") >= 0 || types.some(t => /^image\//.test(t)) && !types.some(t => /^text\/plain/.test(t))) root.session.attach("file_paste", {}, "From the clipboard")
                else words.paste()
            }
        }
    }
}
