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
    Timer { id: later; interval: 600; onTriggered: widget.keep() }
    onTextChanged: if (edit.text !== text && !typing) edit.text = text

    readonly property string shown: preview && text === "" ? "Ask Nora about the tickets for Saturday" : edit.text
    /// A line or two is written large, a longer note small: as large as it fits, and no word breaks
    readonly property int size: {
        const area = body.width * body.height * 0.8, n = shown.length + 24 * (shown.split("\n").length - 1)
        const word = Math.max(1, ...shown.split(/\s+/).map(w => w.length))
        for (const s of [44, 36, Theme.styles.title.pixelSize, Theme.styles.subtitle.pixelSize])
            if (n < 160 && n * s * s * 0.62 < area && word * s * 0.5 < body.width) return s
        return Theme.styles.body.pixelSize
    }
    readonly property string style: size === Theme.styles.body.pixelSize ? "body" : "title"

    // A place something is put into: sunk into the plate while it is empty and while one writes
    Well {
        visible: widget.shown === "" || widget.typing
        anchors { fill: parent; margins: Theme.space2 - widget.padding }
        radius: widget.radius - Theme.space2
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
                selectionColor: Theme.alpha(Theme.accentText, 0.3)
                selectedTextColor: Theme.text
                font.family: Theme.styles[widget.style].family
                font.pixelSize: widget.size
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
        Label { visible: widget.preview; width: parent.width; height: parent.height; wrapMode: Text.Wrap; text: widget.shown; textStyle: widget.style; font.pixelSize: widget.size; lineHeight: widget.size * 1.15; verticalAlignment: Text.AlignTop }
        Label { visible: widget.typing && edit.text === ""; text: "Write here"; textStyle: widget.style; font.pixelSize: widget.size; color: Theme.textMuted }
    }
}
