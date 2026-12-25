// One piece of an answer (ChatReading.js): a paragraph, an item of a list, a heading, a quote, code;
// a table and what else there is are drawn by StrixAppBlock. Its words can be marked together with
// those of the pieces around it (ChatPicker), and passages in them are laid under with the accent.
import QtQuick
import Strix
import ".."
import "../StrixAppMarkdown.js" as Markdown

Item {
    id: root

    required property var piece
    /// The piece over it, or null
    property var over: null
    /// A page of a file: its headings are larger than those in an answer
    property bool page: false
    /// The letters that are marked: [{ from, to }]
    property var spans: []
    /// The TextEdit with its words; null where there are none to mark
    readonly property TextEdit words: body.item && body.item.words !== undefined ? body.item.words : null
    /// It stands inside what is marked and has no words of its own to show it
    property bool covered: false
    signal followed(string link)
    signal pressed(real x, real y, bool extend)
    signal dragged(real x, real y)
    signal released()
    signal doubled(real x, real y)

    readonly property string type: root.piece.type
    readonly property real gap: {
        if (!root.over) return 0
        if (root.type === "item") return root.over.type === "item" ? Theme.space1 : root.over.type === "heading" ? Theme.space2 : Theme.space3
        if (root.type === "heading") return root.piece.level < 3 ? Theme.space5 : Theme.space4
        return root.over.type === "heading" ? Theme.space2 : Theme.space3
    }
    readonly property var look: ({ link: String(Theme.text), code: String(Theme.surfaceRaised), mono: Theme.mono })
    // Bold as a weight the typeface has: for <b> Qt would only smear the letters
    function dressed(text) {
        return "<div style=\"line-height:" + ChatProse.line + "px\">" + Markdown.html(text, root.look).replace(/text-decoration:none/g, "text-decoration:underline")
            .replace(/<b>/g, "<span style=\"font-weight:600\">").replace(/<\/b>/g, "</span>") + "</div>"
    }

    implicitHeight: root.gap + (body.item ? body.item.implicitHeight : 0)

    Loader {
        id: body
        y: root.gap
        width: root.width
        sourceComponent: ({ text: text, item: item, heading: heading, quote: quote, code: code })[root.type] || other
    }

    component Words: TextEdit {
        id: words
        readOnly: true
        selectByMouse: false
        persistentSelection: true
        activeFocusOnPress: false
        textFormat: TextEdit.RichText
        wrapMode: TextEdit.Wrap
        color: Theme.text
        selectionColor: Theme.alpha(Theme.accent, 0.34)
        selectedTextColor: Theme.text
        font { family: Theme.sans; pixelSize: ChatProse.size }

        // The passages with a remark, line by line
        Repeater {
            model: { words.width; words.contentHeight; return root.bars(words, root.spans) }
            Rectangle {
                required property var modelData
                z: -1
                x: modelData.x
                y: modelData.y
                width: modelData.right - modelData.x
                height: modelData.height
                color: Theme.accentSoft
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.accentText }
            }
        }
        // The pointer marks over all pieces, so no TextEdit takes it for itself
        MouseArea {
            id: hand
            anchors.fill: parent
            preventStealing: true
            cursorShape: words.linkAt(mouseX, mouseY) !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
            hoverEnabled: true
            property bool moved: false
            onPressed: mouse => { hand.moved = false; root.pressed(mouse.x, mouse.y, (mouse.modifiers & Qt.ShiftModifier) !== 0) }
            onPositionChanged: mouse => { if (hand.pressed) { hand.moved = true; root.dragged(mouse.x, mouse.y) } }
            onReleased: root.released()
            onDoubleClicked: mouse => root.doubled(mouse.x, mouse.y)
            onClicked: mouse => { const link = words.linkAt(mouse.x, mouse.y); if (link !== "" && !hand.moved) root.followed(link) }
        }
    }
    /// The lines of the marked letters: [{ x, y, right, height }]
    function bars(words, spans) {
        const out = []
        for (const s of spans) {
            let line = null
            for (let i = s.from; i < s.to; i++) {
                const here = words.positionToRectangle(i), next = words.positionToRectangle(i + 1)
                if (!line || Math.abs(here.y - line.y) > 4) { line = { x: here.x, y: here.y, height: here.height, right: here.x }; out.push(line) }
                line.right = Math.max(line.right, Math.abs(next.y - here.y) < 4 ? next.x : here.x + 4)
            }
        }
        return out
    }

    Component {
        id: text
        Words { id: said; readonly property TextEdit words: said; width: root.width; text: root.dressed(root.piece.text) }
    }
    Component {
        id: item
        Item {
            readonly property alias words: said
            readonly property real indent: Theme.space1 + root.piece.depth * 22
            implicitHeight: said.implicitHeight
            Label {
                visible: root.piece.done === null
                x: parent.indent
                y: 1
                width: 18
                height: ChatProse.line
                horizontalAlignment: root.piece.mark === "•" ? Text.AlignLeft : Text.AlignRight
                font.pixelSize: ChatProse.size
                color: Theme.textMuted
                text: root.piece.mark
            }
            Icon { visible: root.piece.done !== null; x: parent.indent; y: 3; name: root.piece.done ? "check" : "square"; color: Theme.textMuted }
            Words { id: said; x: parent.indent + 18 + (root.piece.mark === "•" ? 0 : Theme.space2); width: root.width - x; text: root.dressed(root.piece.text) }
        }
    }
    Component {
        id: heading
        Words {
            id: said
            readonly property TextEdit words: said
            readonly property var style: Theme.styles[(root.page ? ["", "title-lg", "title", "subtitle", "heading"] : ["", "title", "subtitle", "heading", "heading"])[Math.min(4, root.piece.level)]]
            width: root.width
            textFormat: TextEdit.PlainText
            font { family: style.family; pixelSize: style.pixelSize; weight: style.weight; italic: style.italic }
            text: Markdown.plain(root.piece.text)
        }
    }
    Component {
        id: quote
        Item {
            readonly property alias words: said
            implicitHeight: said.implicitHeight
            Rectangle { width: Theme.lineBold; height: parent.height; color: Theme.borderStrong }
            Words { id: said; x: Theme.space4; width: root.width - x; color: Theme.textMuted; text: root.dressed(root.piece.text) }
        }
    }
    Component {
        id: code
        // look: plate because it shows where the lines begin and end that are copied whole
        Rectangle {
            readonly property alias words: lines
            implicitHeight: lines.implicitHeight + 2 * Theme.space3
            radius: Theme.radiusMd
            color: Theme.alpha(Theme.surfaceSunken, 0.6)
            border { width: Theme.lineHair; color: Theme.border }
            Flickable {
                anchors { fill: parent; margins: Theme.space3 }
                contentWidth: lines.implicitWidth
                clip: contentWidth > width
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentWidth > width
                Words { id: lines; textFormat: TextEdit.PlainText; wrapMode: TextEdit.NoWrap; font { family: Theme.mono; pixelSize: Theme.styles.code.pixelSize } text: root.piece.text }
            }
            HoverHandler { id: near }
            CopyButton { anchors { right: parent.right; top: parent.top; margins: Theme.space1 } copies: root.piece.text; near: near.hovered }
        }
    }
    Component {
        id: other
        Item {
            implicitHeight: block.implicitHeight
            Rectangle { visible: root.covered; anchors.fill: parent; color: Theme.alpha(Theme.accent, 0.34) }
            StrixAppBlock { id: block; width: root.width; block: root.piece; first: true; onFollowed: link => root.followed(link) }
        }
    }
}
