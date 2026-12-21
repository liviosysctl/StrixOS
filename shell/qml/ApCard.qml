// A card the stage builds on Aperture's sheet (ApStage, scene `card`), while one watches, as the
// slides set their "FACT:" notes: a rounded card of pale glass with a light inner edge and a soft
// shadow, its first word bold and slanted with a colon, and what it says under it in the same
// bold slanted face. A number counts up in its sentence ("58 GiB."), the lines of a list or of
// the steps come one after the other, each written letter by letter, the steps numbered in
// their sentence. `built` says how far it is, from 0 to 1. The sheet stacks the cards in their
// region (ApSheet), each as tall as what it holds. Folded, when the region is short, it keeps
// only its head.
//   ApCard { card: { title, kind: "list" | "steps" | "number" | "text", lines, number, unit, note }; built: 0.4 }
import QtQuick
import QtQuick.Effects

Item {
    id: card

    required property var card
    property real built: 1
    /// Kept for callers: a card has no colour of its own
    property color tint: ApStyle.theme
    /// Only its head shows: there is no room for more
    property bool folded: false
    signal dismissed()

    readonly property real figure: parseFloat(card.card.number)
    /// The head takes the first tenth, the rest is for what the card holds
    readonly property real head: Math.min(1, built * 10)
    readonly property real p: Math.max(0, (built - 0.1) / 0.9)
    readonly property real pad: ApStyle.px(22)

    /// How high it is with everything it holds, and with its head alone
    readonly property real openHeight: body.implicitHeight + 2 * pad
    readonly property real foldedHeight: title.implicitHeight + 2 * pad
    implicitHeight: folded ? foldedHeight : openHeight

    // The card: pale glass, round corners, a light inner edge and a soft shadow
    Rectangle {
        anchors.fill: parent
        radius: ApStyle.cardRound
        color: ApStyle.card
        border.width: Math.max(1, Math.round(2 * ApStyle.u))
        border.color: ApStyle.cardEdge
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0.12, 0.125, 0.157, 0.18)
            shadowVerticalOffset: ApStyle.px(4)
            shadowBlur: 0.55
            autoPaddingEnabled: true
        }
    }
    Column {
        id: body
        x: card.pad
        y: card.pad
        width: parent.width - 2 * card.pad
        spacing: ApStyle.px(4)
        clip: true
        height: card.height - 2 * card.pad

        Item {
            width: parent.width
            height: title.implicitHeight
            ApText {
                id: title
                width: parent.width - (shut.visible ? shut.width + ApStyle.px(8) : 0)
                kind: "title"
                size: 16
                color: ApStyle.cardInk
                readonly property string all: card.card.title + ":"
                text: ApStyle.wholeTyped(all, Math.ceil(all.length * card.head)) + (card.head < 1 ? "▌" : "")
            }
            ApButton { id: shut; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; ink: ApStyle.cardInk; text: "Dismiss"; visible: hover.hovered; onClicked: card.dismissed() }
        }
        // A number counts up to itself in its sentence; anything else is written
        Says {
            visible: card.card.kind === "number"
            readonly property string counted: isNaN(card.figure) ? card.card.number.slice(0, Math.ceil(card.card.number.length * card.p))
                : String(card.card.number).indexOf(".") >= 0 ? (card.figure * Math.min(1, card.p * 1.5)).toFixed(1)
                : String(Math.round(card.figure * Math.min(1, card.p * 1.5)))
            text: card.p > 0 ? counted + (card.card.unit ? " " + card.card.unit : "") + "." : ""
        }
        Repeater {
            model: card.card.kind === "list" || card.card.kind === "steps" ? card.card.lines : []
            Says {
                id: row
                required property string modelData
                required property int index
                /// How far this line is written: its turn comes after the ones above
                readonly property real q: Math.max(0, Math.min(1, card.p * card.card.lines.length - index))
                readonly property string all: (card.card.kind === "steps" ? (index + 1) + ". " : "") + modelData + (/[.!?:]$/.test(modelData) ? "" : ".")
                opacity: q > 0 ? 1 : 0
                text: ApStyle.wholeTyped(all, Math.ceil(all.length * q)) + (q > 0 && q < 1 ? "▌" : "")
            }
        }
        Says {
            visible: card.card.note !== ""
            // The note comes last, after the number or the lines
            readonly property real q: card.card.kind === "text" ? card.p : Math.max(0, card.p * 3 - 2)
            text: ApStyle.wholeTyped(card.card.note, Math.ceil(card.card.note.length * q)) + (q > 0 && q < 1 ? "▌" : "")
        }
    }
    // What the card says, as the "FACT:" cards say it: bold and slanted, close lines
    component Says: ApText {
        width: body.width
        kind: "title"
        color: ApStyle.cardInk
        wrapMode: Text.Wrap
        lineHeightMode: Text.FixedHeight
        lineHeight: ApStyle.px(20)
        maximumLineCount: 6
        elide: Text.ElideNone
        opacity: card.folded ? 0 : 1
    }
    HoverHandler { id: hover }
}
