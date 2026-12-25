// A command: its word, what it is for, and the text that goes out.
import QtQuick
import Strix

Column {
    id: root

    /// { name, about, text } of the one that is changed, or {}
    required property var command
    /// The words that are taken by the other commands
    property var taken: []
    signal kept(var command)
    signal shut()
    readonly property string word: name.text.trim().replace(/^\//, "").toLowerCase()
    readonly property bool double: root.taken.indexOf(root.word) >= 0
    readonly property bool good: /^[a-z0-9][a-z0-9-]*$/.test(root.word) && !root.double && words.text.trim() !== ""
    topPadding: Theme.space3
    bottomPadding: Theme.space3
    spacing: Theme.space3
    Component.onCompleted: { name.text = root.command.name || ""; about.text = root.command.about || ""; words.text = root.command.text || ""; name.field.forceActiveFocus() }
    Keys.onEscapePressed: root.shut()
    function keep() { if (root.good) root.kept({ name: root.word, about: about.text.trim(), text: words.text.trim() }) }

    Row {
        width: parent.width
        spacing: Theme.space2
        TextField { id: name; width: 130; placeholderText: "/word"; field.Accessible.name: "The word after the slash"; field.font.family: Theme.mono; error: root.double ? "Is there already" : ""; onAccepted: root.keep() }
        TextField { id: about; width: parent.width - name.width - parent.spacing; placeholderText: "What it is for"; field.Accessible.name: "What it is for"; onAccepted: root.keep() }
    }
    Rectangle {
        width: parent.width
        height: Math.max(84, words.implicitHeight + 2 * Theme.space2)
        radius: Theme.radiusMd
        color: Theme.alpha(Theme.surfaceSunken, 0.5)
        border { width: Theme.lineHair; color: words.activeFocus ? Theme.focus : Theme.alpha(Theme.text, 0.28) }
        ChatWords { id: words; x: Theme.space2; y: Theme.space2; width: parent.width - 2 * x; height: parent.height - 2 * y; font.pixelSize: 13; hint: "What is sent. {} stands for what you type after the word."; onSent: root.keep() }
    }
    Row {
        spacing: Theme.space1
        Button { text: root.command.name === undefined ? "Add it" : "Keep it"; enabled: root.good; onClicked: root.keep() }
        Button { variant: "quiet"; text: "Leave it"; onClicked: root.shut() }
    }
}
