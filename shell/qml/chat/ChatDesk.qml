// A file that is typed into: its text as it is written, and to keep it as a new version.
import QtQuick
import Strix
import ".."

FocusScope {
    id: root

    property string source
    signal kept(string words)
    signal shut()
    readonly property bool changed: words.text !== root.source
    focus: true
    Component.onCompleted: { words.text = root.source; words.cursorPosition = 0; Qt.callLater(words.forceActiveFocus) }
    function keep() { if (root.changed) root.kept(words.text); else root.shut() }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_S && event.modifiers === Qt.ControlModifier) root.keep()
        else if (event.key === Qt.Key_Escape && !root.changed) root.shut()
        else if (event.key !== Qt.Key_Escape) return
        event.accepted = true
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; rightMargin: Theme.space5; top: parent.top; bottom: acts.top; bottomMargin: Theme.space3 }
        radius: Theme.radiusMd
        color: Theme.alpha(Theme.surfaceSunken, 0.6)
        border { width: Theme.lineHair; color: words.activeFocus ? Theme.textMuted : Theme.borderStrong }
        Flickable {
            id: flick
            anchors { fill: parent; margins: Theme.space3 }
            contentHeight: words.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            TextEdit {
                id: words
                width: flick.width
                height: Math.max(flick.height, implicitHeight)
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                selectByMouse: true
                focus: true
                color: Theme.text
                selectionColor: Theme.accentSoft
                selectedTextColor: Theme.text
                font { family: Theme.mono; pixelSize: 13 }
                Accessible.name: "Text of the file"
                cursorDelegate: Rectangle { width: 1; color: Theme.accent; visible: words.cursorVisible }
                onCursorRectangleChanged: {
                    const r = cursorRectangle
                    if (r.y < flick.contentY) flick.contentY = r.y
                    else if (r.y + r.height > flick.contentY + flick.height) flick.contentY = r.y + r.height - flick.height
                }
            }
        }
    }
    Row {
        id: acts
        anchors { left: parent.left; bottom: parent.bottom; bottomMargin: Theme.space4 }
        spacing: Theme.space1
        Button { text: "Keep it as a new version"; enabled: root.changed; onClicked: root.keep(); Hint { of: parent; text: "Keep it"; keys: "Ctrl S" } }
        Button { variant: "quiet"; text: root.changed ? "Leave it as it was" : "Back"; onClicked: root.shut() }
    }
}
