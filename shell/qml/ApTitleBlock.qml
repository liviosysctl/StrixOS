// The title block of a slide of Aperture: the name of the programme in the bold slanted face, legal
// lines in the small slanted print, and on one line the copyright and the name of the place in
// light slanted capitals. On a slide of its own it is right-aligned, the largest words after the
// mark; in the margin of the first slide (`margin`) it stands on the edge the notes over it begin
// on, on two lines and no larger than it must be: it names the slide, it tells nothing.
//   ApTitleBlock { title: "Machine Inventory Initiative"; legal: "…"; name: "THE FLEET" }
import QtQuick

Column {
    id: block

    property string title
    property string legal
    property string name
    property bool margin: false
    readonly property int side: margin ? Text.AlignLeft : Text.AlignRight

    spacing: ApStyle.px(3)
    ApText {
        id: blockTitle
        width: parent.width
        horizontalAlignment: block.side
        kind: "display"
        size: block.margin ? 32 : 46
        wrapMode: block.margin ? Text.WordWrap : Text.NoWrap
        maximumLineCount: 2
        fontSizeMode: block.margin ? Text.FixedSize : Text.HorizontalFit
        minimumPixelSize: ApStyle.px(28)
        elide: Text.ElideNone
        text: block.title
    }
    ApText {
        x: block.margin ? 0 : parent.width - width
        width: block.margin ? parent.width : Math.min(parent.width, Math.max(blockTitle.contentWidth, ApStyle.px(420)))
        horizontalAlignment: block.side
        kind: "legal"
        size: 15
        color: ApStyle.inkSoft
        lineHeight: ApStyle.univers ? 0.95 : 1.05
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        text: ApStyle.unwidowed(block.legal)
    }
    Item {
        width: parent.width
        height: blockName.height
        ApText {
            id: blockName
            x: block.margin ? 0 : parent.width - width
            kind: "caps"
            size: block.margin ? 28 : 40
            elide: Text.ElideNone
            text: block.name
        }
        // In the margin the legal line says it
        ApText {
            visible: !block.margin
            x: blockName.x - width - ApStyle.px(26)
            anchors.baseline: blockName.baseline
            kind: "legal"
            size: 15
            color: ApStyle.inkSoft
            elide: Text.ElideNone
            text: "© " + new Date().getFullYear() + " All Rights Reserved"
        }
    }
}
