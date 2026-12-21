// A card the stage builds on Aperture's sheet (ApStage, scene `card`), while one watches: the
// plate lands, the head is written, then a number counts up or the lines come one after the
// other, each written letter by letter. `built` says how far it is, from 0 to 1. The sheet gives
// it whole rows of its grid (ApSheet): its plate fills them, what it holds stands at the top.
// Folded, when the rows are short, it keeps only its head.
//   ApCard { card: { title, kind: "list" | "steps" | "number" | "text", lines, number, unit, note }; built: 0.4 }
import QtQuick

Item {
    id: card

    required property var card
    property real built: 1
    property color tint: ApStyle.theme
    /// Only its head shows: there is no room for more
    property bool folded: false
    signal dismissed()

    readonly property real figure: parseFloat(card.card.number)
    /// The head takes the first tenth, the rest is for what the card holds
    readonly property real head: Math.min(1, built * 10)
    readonly property real p: Math.max(0, (built - 0.1) / 0.9)

    /// How high it is with everything it holds, and with its head alone
    readonly property real openHeight: body.implicitHeight + ApStyle.px(28)
    clip: true
    implicitHeight: folded ? body.y + title.implicitHeight + ApStyle.px(14) : openHeight

    // Paper, the plate of the slide: pale, square, a fine line around it, no shadow, and the
    // colour of who put it there as a bar down its left edge, drawn as the head is written
    Rectangle {
        id: plate
        anchors.fill: parent
        color: ApStyle.plate
        border.width: ApStyle.line
        border.color: ApStyle.hair
        Rectangle { width: ApStyle.px(4); height: parent.height * card.head; color: card.tint }
    }
    Column {
        id: body
        x: ApStyle.px(4 + 14)
        y: ApStyle.px(14)
        width: parent.width - x - ApStyle.px(14)
        spacing: ApStyle.px(6)

        Item {
            width: parent.width
            height: title.implicitHeight
            ApText {
                id: title
                width: parent.width - ApStyle.px(34)
                kind: "lead"
                size: 26
                text: ApStyle.wholeTyped(card.card.title, Math.ceil(card.card.title.length * card.head)) + (card.head < 1 ? "▌" : "")
            }
            ApButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; bare: true; symbol: "x"; visible: hover.hovered; onClicked: card.dismissed() }
        }

        Row {
            visible: card.card.kind === "number"
            opacity: card.folded ? 0 : 1
            spacing: ApStyle.px(10)
            ApText {
                id: big
                kind: "numeral"
                // A number counts up to itself; anything else is written
                text: isNaN(card.figure) ? card.card.number.slice(0, Math.ceil(card.card.number.length * card.p))
                    : String(card.card.number).indexOf(".") >= 0 ? (card.figure * Math.min(1, card.p * 1.5)).toFixed(1)
                    : Math.round(card.figure * Math.min(1, card.p * 1.5))
            }
            ApText { anchors.baseline: big.baseline; kind: "title"; size: 24; color: ApStyle.inkSoft; text: card.card.unit }
        }
        Repeater {
            model: card.card.kind === "list" || card.card.kind === "steps" ? card.card.lines : []
            Item {
                id: row
                required property string modelData
                required property int index
                /// How far this line is written: its turn comes after the ones above
                readonly property real q: Math.max(0, Math.min(1, card.p * card.card.lines.length - index))
                width: body.width
                height: Math.max(ApStyle.px(32), words.implicitHeight + ApStyle.px(8))
                opacity: q > 0 && !card.folded ? 1 : 0
                Rectangle {
                    y: ApStyle.px(card.card.kind === "steps" ? 3 : 11)
                    width: ApStyle.px(card.card.kind === "steps" ? 26 : 9)
                    height: width
                    x: card.card.kind === "steps" ? 0 : ApStyle.px(6)
                    radius: card.card.kind === "steps" ? width / 2 : 0
                    color: card.card.kind === "steps" ? ApStyle.ink : card.tint
                    scale: Math.min(1, row.q * 4)
                    ApText { visible: card.card.kind === "steps"; anchors.centerIn: parent; kind: "title"; size: 16; elide: Text.ElideNone; color: ApStyle.paper; text: row.index + 1 }
                }
                ApText {
                    id: words
                    x: ApStyle.px(38)
                    y: ApStyle.px(3)
                    width: parent.width - x
                    size: 19
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    text: ApStyle.wholeTyped(row.modelData, Math.ceil(row.modelData.length * row.q)) + (row.q > 0 && row.q < 1 ? "▌" : "")
                }
            }
        }
        ApText {
            visible: card.card.note !== ""
            opacity: card.folded ? 0 : 1
            width: parent.width
            size: 18
            wrapMode: Text.Wrap
            lineHeight: 1.3
            maximumLineCount: 6
            color: card.card.kind === "text" ? ApStyle.ink : ApStyle.inkSoft
            // The note comes last, after the number or the lines
            readonly property real q: card.card.kind === "text" ? card.p : Math.max(0, card.p * 3 - 2)
            text: ApStyle.wholeTyped(card.card.note, Math.ceil(card.card.note.length * q)) + (q > 0 && q < 1 ? "▌" : "")
        }
    }
    HoverHandler { id: hover }
}
