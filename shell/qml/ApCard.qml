// A card the stage builds on Aperture's sheet (ApStage, scene `card`), while one watches, set as
// the sign of a test chamber: the plate lands, the head is written and the rule under it is
// drawn, then a number counts up in the tall figures of a chamber number, or the lines come one
// after the other, each written letter by letter beside its tile. `built` says how far it is,
// from 0 to 1. The sheet gives it whole rows of its grid (ApSheet): its plate fills them, what
// it holds stands at the top. Folded, when the rows are short, it keeps only its head.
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
    readonly property real openHeight: body.implicitHeight + ApStyle.px(30)
    clip: true
    implicitHeight: folded ? body.y + title.implicitHeight + ApStyle.px(16) : openHeight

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
        x: ApStyle.px(4 + 18)
        y: ApStyle.px(14)
        width: parent.width - x - ApStyle.px(18)
        spacing: ApStyle.px(8)

        Item {
            width: parent.width
            height: title.implicitHeight
            ApText {
                id: title
                width: parent.width - ApStyle.px(34)
                kind: "lead"
                size: 28
                text: ApStyle.wholeTyped(card.card.title, Math.ceil(card.card.title.length * card.head)) + (card.head < 1 ? "▌" : "")
            }
            ApButton { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; bare: true; symbol: "x"; visible: hover.hovered; onClicked: card.dismissed() }
        }
        // The rule of the sign under the head, drawn from the left while the head is written
        Rectangle {
            visible: !card.folded
            width: parent.width * card.head
            height: Math.max(2, Math.round(2 * ApStyle.u))
            color: ApStyle.alpha(ApStyle.ink, 0.82)
        }

        Row {
            visible: card.card.kind === "number"
            opacity: card.folded ? 0 : 1
            spacing: ApStyle.px(10)
            ApText {
                id: big
                kind: "numeral"
                size: 104
                // The figures sit close under the rule, as a chamber number does
                height: implicitHeight - ApStyle.px(22)
                verticalAlignment: Text.AlignBottom
                // A number counts up to itself; anything else is written
                text: isNaN(card.figure) ? card.card.number.slice(0, Math.ceil(card.card.number.length * card.p))
                    : String(card.card.number).indexOf(".") >= 0 ? (card.figure * Math.min(1, card.p * 1.5)).toFixed(1)
                    : Math.round(card.figure * Math.min(1, card.p * 1.5))
            }
            ApText { anchors.baseline: big.baseline; kind: "title"; size: 26; color: ApStyle.inkSoft; text: card.card.unit }
        }
        Repeater {
            model: card.card.kind === "list" || card.card.kind === "steps" ? card.card.lines : []
            Item {
                id: row
                required property string modelData
                required property int index
                /// How far this line is written: its turn comes after the ones above
                readonly property real q: Math.max(0, Math.min(1, card.p * card.card.lines.length - index))
                readonly property bool steps: card.card.kind === "steps"
                width: body.width
                height: Math.max(ApStyle.px(32), words.implicitHeight + ApStyle.px(8))
                opacity: q > 0 && !card.folded ? 1 : 0
                // A step has its number on a tile of the sign, lined while it is written and
                // pale once it stands; a line of a list has a small square of the house colour
                ApIcon {
                    visible: row.steps
                    y: ApStyle.px(1)
                    size: ApStyle.px(26)
                    lamp: row.q < 1 ? "plain" : "lit"
                    text: row.index + 1
                    scale: Math.min(1, row.q * 4)
                }
                Rectangle {
                    visible: !row.steps
                    x: ApStyle.px(6)
                    y: ApStyle.px(11)
                    width: ApStyle.px(9)
                    height: width
                    color: card.tint
                    scale: Math.min(1, row.q * 4)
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
