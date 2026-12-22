// The line to write something new on, as a form has it: a rule, and over it in faint slanted
// print what belongs there.
//   ApWrite { hint: "A new to-do"; onAccepted: text => … }
import QtQuick

Item {
    id: write

    property string hint
    property real size: 17
    signal accepted(string text)

    height: ApStyle.px(size * 2.6)

    TextInput {
        id: input
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        color: ApStyle.ink
        selectionColor: ApStyle.alpha(ApStyle.ink, 0.18)
        selectedTextColor: ApStyle.ink
        font { family: ApStyle.sans; pixelSize: Math.max(1, ApStyle.px(write.size)) }
        clip: true
        onAccepted: { if (text.trim() !== "") { write.accepted(text.trim()); text = "" } }
    }
    ApText { visible: input.text === ""; anchors.verticalCenter: parent.verticalCenter; kind: "legal"; size: write.size; color: ApStyle.inkFaint; text: write.hint }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: ApStyle.line; color: ApStyle.rule; opacity: input.activeFocus ? 1 : 0.6 }
    // Anywhere on the line, not only on the letters
    TapHandler { onTapped: input.forceActiveFocus() }
    HoverHandler { cursorShape: Qt.IBeamCursor }
}
