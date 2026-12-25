// One block of a text in Markdown (StrixAppMarkdown.js): a heading, a paragraph, a list, a table,
// code that can be copied, a quote. Text can be marked and copied, links are handed on.
//   StrixAppBlock { width: 640; block: modelData; repo: "infra/StrixPlan"; path: "README.md"; onFollowed: link => … }
import QtQuick
import Quickshell
import Strix
import "StrixAppMarkdown.js" as Markdown

Item {
    id: root

    required property var block
    /// The page it stands on, for links beside it
    property string repo
    property string path
    /// The first block has nothing over it
    property bool first: false
    /// How large its words are
    property int size: 14
    signal followed(string link)

    readonly property real gap: first ? 0 : block.type === "heading" ? [0, Theme.space6, Theme.space6, Theme.space5, Theme.space4, Theme.space4, Theme.space4][block.level]
        : Theme.space3
    /// What belongs to an item of a list stands under its words
    readonly property real inset: block.inset ? 40 : 0
    implicitHeight: gap + (body.item ? body.item.implicitHeight : 0)
    readonly property var look: ({ link: String(Theme.accentText), code: String(Theme.surfaceRaised), mono: Theme.mono })
    function text(s) { return Markdown.html(Markdown.linked(s, root.repo, root.path), root.look) }

    component Words: TextEdit {
        id: words
        width: root.width - root.inset
        readOnly: true
        selectByMouse: true
        textFormat: TextEdit.RichText
        wrapMode: TextEdit.Wrap
        color: Theme.text
        selectionColor: Theme.accentSoft
        selectedTextColor: Theme.text
        font { family: Theme.sans; pixelSize: root.size }
        onLinkActivated: link => root.followed(link)
        HoverHandler { cursorShape: words.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor }
    }

    Loader {
        id: body
        x: root.inset
        y: root.gap
        width: root.width - root.inset
        sourceComponent: ({ heading: heading, text: words, list: list, quote: quote, code: code, table: table, rule: rule, image: image })[root.block.type]
    }
    Component { id: words; Words { text: root.text(root.block.text) } }
    Component { id: list; Words { text: Markdown.list(Markdown.linked(root.block.text, root.repo, root.path), root.look) } }
    Component {
        id: heading
        Label {
            width: root.width
            wrapMode: Text.WordWrap
            textStyle: ["", "title-lg", "title", "subtitle", "heading", "label", "label"][root.block.level]
            color: Theme.text
            text: Markdown.plain(root.block.text)
        }
    }
    Component {
        id: quote
        Item {
            implicitHeight: said.implicitHeight
            Rectangle { width: Theme.lineBold; height: parent.height; radius: width / 2; color: Theme.borderStrong }
            Words { id: said; x: Theme.space4; width: root.width - x; color: Theme.textMuted; text: root.text(root.block.text) }
        }
    }
    Component { id: rule; Rectangle { implicitHeight: Theme.lineHair; color: Theme.border } }
    Component {
        id: image
        // The pictures stay on Forgejo for now: the line says which one belongs here
        Label { width: root.width; wrapMode: Text.WordWrap; textStyle: "caption"; color: Theme.textFaint; text: "Picture: " + (root.block.alt || root.block.src) }
    }
    Component {
        id: code
        // look: plate because it shows where the lines begin and end that are copied whole
        Rectangle {
            implicitHeight: lines.implicitHeight + 2 * Theme.space3
            radius: Theme.radiusMd
            color: Theme.surfaceSunken
            border.width: Theme.lineHair
            border.color: Theme.border
            Flickable {
                anchors { fill: parent; margins: Theme.space3 }
                contentWidth: lines.implicitWidth
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentWidth > width
                TextEdit {
                    id: lines
                    readOnly: true
                    selectByMouse: true
                    textFormat: TextEdit.PlainText
                    color: Theme.text
                    selectionColor: Theme.accentSoft
                    selectedTextColor: Theme.text
                    font { family: Theme.mono; pixelSize: Theme.styles.code.pixelSize }
                    text: root.block.text
                }
            }
            HoverHandler { id: near }
            Button {
                id: copy
                property bool taken: false
                visible: near.hovered || taken
                anchors { right: parent.right; top: parent.top; margins: Theme.space1 }
                text: taken ? "Copied" : "Copy"
                onClicked: { Quickshell.clipboardText = root.block.text; taken = true; rest.restart() }
                Timer { id: rest; interval: 1600; onTriggered: copy.taken = false }
            }
        }
    }
    Component {
        id: table
        Column {
            id: grid
            // Every column as wide as what it holds asks for, a long one no more than its share
            readonly property var widths: {
                const b = root.block, n = b.head.length, air = Theme.space4
                const asks = b.head.map((h, c) => Math.max(Markdown.plain(h).length, ...b.rows.map(r => Math.min(60, Markdown.plain(r[c]).length))) + 1)
                const wide = root.width - air * (n - 1), unit = 7.2
                const wanted = asks.map(a => Math.max(44, a * unit)), sum = wanted.reduce((a, w) => a + w, 0)
                if (sum <= wide) return wanted.map(w => w * Math.min(wide / sum, 1.35))
                // What there is is poured in evenly: a short column gets all it asks for, the long
                // ones the same width each
                let level = 0, rest = wide, open = wanted.slice().sort((a, b) => a - b)
                while (open.length > 0) { level = rest / open.length; if (open[0] > level) break; rest -= open.shift() }
                return wanted.map(w => Math.min(w, open.length > 0 ? level : w))
            }
            /// Its lines end where its last column does
            readonly property real whole: Math.min(root.width, grid.widths.reduce((a, w) => a + w + Theme.space4, -Theme.space4))
            component Line: Item {
                id: line
                property var cells: []
                property bool headed: false
                width: grid.whole
                height: row.implicitHeight + 2 * Theme.space2
                Row {
                    id: row
                    y: Theme.space2
                    spacing: Theme.space4
                    Repeater {
                        model: line.cells
                        Words {
                            required property string modelData
                            required property int index
                            width: grid.widths[index] || 60
                            horizontalAlignment: root.block.numeric[index] ? TextEdit.AlignRight : TextEdit.AlignLeft
                            font { family: Theme.sans; pixelSize: line.headed ? Theme.styles.caption.pixelSize : Theme.styles.body.pixelSize; weight: line.headed ? Font.DemiBold : Font.Normal }
                            color: line.headed ? Theme.textMuted : Theme.text
                            text: root.text(modelData)
                        }
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: line.headed ? Theme.borderStrong : Theme.border }
            }
            Line { cells: root.block.head; headed: true }
            Repeater { model: root.block.rows; Line { required property var modelData; cells: modelData } }
        }
    }
}
