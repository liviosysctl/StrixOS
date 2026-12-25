// What one of the staff wrote, as it is read: the blocks of StrixAppText, with more air between the
// lines, and with the passages Livio marked. A mark is a remark that is not sent yet; its note
// stands in the margin beside it (ChatTurn).
//   ChatText { width: 600; source: turn.text; remarks: turn.remarks }
import QtQuick
import Strix
import qs
import "../StrixAppMarkdown.js" as Markdown

Column {
    id: root

    property string source
    /// [{ quote, note }]
    property var remarks: []
    signal followed(string link)

    readonly property var look: ({ link: String(Theme.accentText), code: String(Theme.surfaceRaised), mono: Theme.mono })
    function dressed(html) {
        let s = html
        for (const r of root.remarks) {
            const words = Markdown.escaped(r.quote)
            if (s.indexOf(words) >= 0) s = s.replace(words, "<span style=\"background-color:" + Theme.accentSoft + "; color:" + Theme.text + "\">" + words + "</span>")
        }
        return "<style>ul, ol { margin-top: 0; margin-bottom: 0; margin-left: 18px; -qt-list-indent: 0 } li { margin-bottom: 4px }</style><div style=\"line-height:142%\">" + s + "</div>"
    }
    /// Where a passage stands, from the top of this text; -1 when it is not in it
    function spot(quote) {
        for (let i = 0; i < parts.count; i++) {
            const part = parts.itemAt(i)
            if (!part || !part.words) continue
            const at = part.words.getText(0, part.words.length).indexOf(quote)
            if (at >= 0) return part.y + part.gap + part.words.positionToRectangle(at).y
        }
        return -1
    }

    Repeater {
        id: parts
        model: Markdown.blocks(root.source)
        Item {
            id: part
            required property var modelData
            required property int index
            readonly property bool own: ["text", "list"].indexOf(modelData.type) >= 0
            readonly property Item words: own ? body.item : null
            readonly property real gap: index === 0 ? 0 : modelData.type === "heading" ? Theme.space5 : Theme.space3
            width: root.width
            implicitHeight: gap + (body.item ? body.item.implicitHeight : 0)
            Loader {
                id: body
                y: part.gap
                width: parent.width
                sourceComponent: part.own ? mine : theirs
            }
            Component {
                id: mine
                TextEdit {
                    id: words
                    readOnly: true
                    selectByMouse: true
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.Wrap
                    color: Theme.text
                    selectionColor: Theme.accentSoft
                    selectedTextColor: Theme.text
                    font { family: Theme.sans; pixelSize: 14 }
                    text: root.dressed(part.modelData.type === "list" ? Markdown.list(part.modelData.text, root.look) : Markdown.html(part.modelData.text, root.look))
                    onLinkActivated: link => root.followed(link)
                    HoverHandler { cursorShape: words.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor }
                }
            }
            Component { id: theirs; StrixAppBlock { width: root.width; block: part.modelData; first: true; onFollowed: link => root.followed(link) } }
        }
    }
}
