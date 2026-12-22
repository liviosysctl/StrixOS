// A few lines to keep in sight. A press on it writes; a press elsewhere, or Escape, is enough to keep
// them. They stand in the entry of the widget (~/.config/strix/widgets.json) and go nowhere else.
import QtQuick
import Strix
import qs.widgets.parts

DeskWidget {
    id: widget

    property string text: ""

    opens: typing ? "" : "Write"
    onOpened: write()
    function write() { typing = true; edit.forceActiveFocus(); edit.cursorPosition = edit.length }
    onTypingChanged: if (!typing) { edit.focus = false; keep() }
    function keep() { later.stop(); if (edit.text !== text) kept("text", edit.text) }
    Timer { id: later; interval: 1500; onTriggered: widget.keep() }
    onTextChanged: if (edit.text !== text && !typing) edit.text = text

    readonly property string shown: preview && text === "" ? "Ask Nora about the tickets for Saturday" : edit.text
    /// A line or two is written large, a longer note small: as large as it fits
    readonly property string style: {
        const area = body.width * body.height, n = shown.length + 24 * (shown.split("\n").length - 1)
        return n * 26 * 26 * 0.62 < area * 0.8 && n < 90 ? "title" : n * 20 * 20 * 0.6 < area * 0.8 && n < 160 ? "subtitle" : "body"
    }

    Nothing {
        visible: widget.shown === "" && !widget.typing
        iconName: "sticky-note"
        title: "An empty note"
        text: "Press to write something down."
    }
    Item {
        id: body
        anchors.fill: parent
        Flickable {
            anchors.fill: parent
            clip: contentHeight > height
            contentWidth: width
            contentHeight: edit.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            TextEdit {
                id: edit
                width: parent.width
                height: Math.max(implicitHeight, body.height)
                visible: !widget.preview
                enabled: widget.typing
                wrapMode: TextEdit.Wrap
                color: Theme.text
                selectionColor: Theme.accent
                selectedTextColor: Theme.inkOnAccent
                font.family: Theme.styles[widget.style].family
                font.pixelSize: Theme.styles[widget.style].pixelSize
                font.weight: Theme.styles[widget.style].weight
                renderType: Text.NativeRendering
                Accessible.name: "Note"
                Component.onCompleted: text = widget.text
                onTextChanged: if (widget.typing) later.restart()
                Keys.onEscapePressed: widget.typing = false
                onCursorRectangleChanged: {
                    const f = parent.parent
                    if (cursorRectangle.y < f.contentY) f.contentY = cursorRectangle.y
                    else if (cursorRectangle.y + cursorRectangle.height > f.contentY + f.height) f.contentY = cursorRectangle.y + cursorRectangle.height - f.height
                }
            }
        }
        Label { visible: widget.preview; width: parent.width; height: parent.height; wrapMode: Text.Wrap; text: widget.shown; textStyle: widget.style; verticalAlignment: Text.AlignTop }
        Label { visible: widget.typing && edit.text === ""; text: "Write here"; textStyle: widget.style; color: Theme.textMuted }
    }
}
