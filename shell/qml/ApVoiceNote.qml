// GLaDOS's own note on Aperture's slide (ApSheet), in the row under her, as every speaking thing
// on the slides has its words beside it: her greeting as its first words, after it what she
// thinks matters now (ApModel.hint), and under them the line to ask her, a hairline with the word
// for it. Where something suggests a question, the empty line shows it, and Tab takes it over.
import QtQuick

Item {
    id: voice

    required property var ap
    /// The line has the keyboard
    readonly property bool writing: field.activeFocus
    /// The line she is asked on, and the height of the whole note
    readonly property alias line: askLine
    readonly property real tall: askLine.y + askLine.height
    function ask() { field.forceActiveFocus() }

    ApNote {
        id: hello
        width: parent.width
        lead: voice.ap.greeting
        said: voice.ap.hint.said
    }
    Item {
        id: askLine
        y: hello.height + ApStyle.px(8)
        width: parent.width
        height: ApStyle.px(34)
        /// The question that suggests itself, while nothing is written
        readonly property string offer: field.text === "" && !voice.ap.thinking ? voice.ap.hint.ask : ""
        TextInput {
            id: field
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: ApStyle.px(6) }
            color: ApStyle.ink
            selectionColor: ApStyle.alpha(ApStyle.blue, 0.3)
            selectedTextColor: ApStyle.ink
            font { family: ApStyle.sans; pixelSize: ApStyle.px(19) }
            clip: true
            enabled: !voice.ap.thinking
            onAccepted: { if (text.trim() !== "") { voice.ap.say(text.trim()); text = "" } }
            // Escape empties the line first; only an empty one leaves it to the sheet
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && text !== ""
            Keys.onEscapePressed: event => { if (text !== "") text = ""; else event.accepted = false }
            Keys.onTabPressed: event => { if (askLine.offer !== "") text = askLine.offer; else event.accepted = false }
        }
        ApText {
            visible: field.text === ""
            anchors { left: field.left; right: key.visible ? key.left : field.right; rightMargin: ApStyle.px(8); baseline: field.baseline }
            kind: "legal"
            size: 18
            color: ApStyle.inkSoft
            text: voice.ap.thinking ? "GLaDOS thinks …" : askLine.offer !== "" ? askLine.offer : "Ask GLaDOS"
        }
        // The key that takes the question over
        ApText {
            id: key
            visible: askLine.offer !== "" && field.activeFocus
            anchors { right: field.right; baseline: field.baseline }
            kind: "label"
            color: ApStyle.inkSoft
            text: "Tab"
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: field.activeFocus ? Math.max(1, Math.round(2 * ApStyle.u)) : ApStyle.line; color: ApStyle.rule }
        // While she thinks, a third of the line runs along it, blue: it is now
        Rectangle {
            id: run
            property real at: 0
            visible: voice.ap.thinking
            anchors.bottom: parent.bottom
            x: (parent.width - width) * at
            width: parent.width / 3
            height: Math.max(1, Math.round(2 * ApStyle.u))
            color: ApStyle.blue
            SequentialAnimation on at {
                running: run.visible
                loops: Animation.Infinite
                NumberAnimation { from: 0; to: 1; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1; to: 0; duration: 900; easing.type: Easing.InOutSine }
            }
        }
        TapHandler { onTapped: field.forceActiveFocus() }
        HoverHandler { cursorShape: Qt.IBeamCursor }
    }
}
