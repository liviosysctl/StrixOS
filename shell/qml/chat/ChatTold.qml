// What the staff of a project are told at the beginning of every chat in it. Pressed, it is changed
// where it stands.
import QtQuick
import Strix

Column {
    id: root

    property string text
    property bool changing: false
    signal kept(string words)
    spacing: Theme.space2

    function begin() { root.changing = true; words.text = root.text; words.forceActiveFocus() }
    function keep() { root.changing = false; if (words.text.trim() !== root.text.trim()) root.kept(words.text.trim()) }

    ChatTitle {
        width: parent.width
        text: "What they are told"
        ChatAct { visible: !root.changing; iconName: "pencil"; says: "Change it"; onClicked: root.begin() }
    }
    ChatText { visible: !root.changing && root.text !== ""; width: parent.width; source: root.text }
    Label { visible: !root.changing && root.text === ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: "Nothing yet. What is written here counts in every chat of this project." }
    Rectangle {
        visible: root.changing
        width: parent.width
        height: words.implicitHeight + 2 * Theme.space3
        radius: Theme.radiusMd
        color: Theme.alpha(Theme.surfaceSunken, 0.6)
        border { width: Theme.lineHair; color: Theme.textMuted }
        ChatWords {
            id: words
            x: Theme.space3
            y: Theme.space3
            width: parent.width - 2 * x
            hint: "What they should always know and keep to"
            // Here Enter begins a line; Ctrl S and the button keep it
            first: event => {
                if (event.key === Qt.Key_S && event.modifiers === Qt.ControlModifier) { root.keep(); return true }
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !event.modifiers) { words.insert(words.cursorPosition, "\n"); return true }
                return false
            }
            Keys.onEscapePressed: root.changing = false
        }
    }
    Row {
        visible: root.changing
        spacing: Theme.space1
        Button { text: "Keep it"; onClicked: root.keep() }
        Button { variant: "quiet"; text: "Leave it as it was"; onClicked: root.changing = false }
    }
}
