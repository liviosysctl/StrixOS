// Words that Livio types, over as many lines as they need: Enter sends them, Shift Enter begins a
// new line, Tab goes on to what comes next. The well around them belongs to who uses it.
import QtQuick
import Strix

TextEdit {
    id: root

    property string hint
    /// As large as a label: in a form, where one does not read but fills in
    property bool small: false
    signal sent()
    /// Looks at a key before the words do; true when it was for something else
    property var first: event => false

    wrapMode: TextEdit.Wrap
    textFormat: TextEdit.PlainText
    selectByMouse: true
    color: Theme.text
    selectionColor: Theme.accentSoft
    selectedTextColor: Theme.text
    font { family: Theme.sans; pixelSize: root.small ? Theme.styles.body.pixelSize : ChatProse.size }
    activeFocusOnTab: true
    cursorDelegate: Rectangle { width: 1; color: Theme.accent; visible: root.cursorVisible }
    Accessible.role: Accessible.EditableText
    HoverHandler { cursorShape: Qt.IBeamCursor }

    Label {
        visible: root.length === 0 && root.preeditText === ""
        width: root.width
        height: root.cursorRectangle.height
        elide: Text.ElideRight
        font.pixelSize: root.font.pixelSize
        color: Theme.textFaint
        text: root.hint
    }
    Keys.onPressed: event => {
        if (root.first(event)) { event.accepted = true; return }
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            const on = event.key === Qt.Key_Tab, next = root.nextItemInFocusChain(on)
            if (next) next.forceActiveFocus(on ? Qt.TabFocusReason : Qt.BacktabFocusReason)
            event.accepted = true
            return
        }
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return
        if (event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier)) { if (!(event.modifiers & Qt.ShiftModifier)) return; root.insert(root.cursorPosition, "\n") }
        else root.sent()
        event.accepted = true
    }
}
