// A key on the slide of Aperture: a word or a symbol, square as the frame, flat, one height for
// all. `accent` is the one thing to do and is orange; the others with a word have a fine line
// around them, dark on the paper and light on the smoked glass of what GLaDOS says (`onGlass`);
// `bare` has no line, and its symbol stands on a tile of the signs of the test chambers
// (ApIcon): pale, and dark under the pointer, as a sign lights what is meant; `key` is a key of
// the desk, which gives a little when pressed.
//   ApButton { text: "Arrange"; symbol: "pencil"; bare: true; onClicked: … }   ApButton { symbol: "x"; onClicked: … }
import QtQuick
import Aperture

Rectangle {
    id: root

    property string text
    property string symbol
    property bool accent: false
    property bool onGlass: false
    /// Without a line around it: an arrow in the head of a figure
    property bool bare: false
    /// A key of the desk (the foot of the sheet, a form): it stands up from it and goes down
    /// when pressed
    property bool key: false
    signal clicked()

    readonly property bool hot: hover.hovered && enabled
    readonly property color fore: accent ? ApStyle.ink : onGlass ? ApStyle.glass : hot ? ApStyle.ink : ApStyle.inkSoft
    /// A bare key has its symbol on a tile of the sign; on orange, on glass and inside a line
    /// around the key it stands alone
    readonly property bool tiled: symbol !== "" && bare && !accent && !onGlass

    implicitHeight: ApStyle.px(34)
    implicitWidth: Math.max(implicitHeight, row.width + (tiled ? ApStyle.px(10) : ApStyle.px(28)))
    radius: 0
    transform: Translate { y: (root.key || root.tiled) && tap.pressed ? ApStyle.px(1) : 0 }
    color: accent ? (hot ? Qt.lighter(ApStyle.orange, 1.1) : ApStyle.orange)
        : onGlass ? (hot ? ApStyle.alpha(ApStyle.glass, 0.14) : "transparent")
        : hot && !tiled ? ApStyle.paperDeep : "transparent"
    border.width: accent || bare ? 0 : ApStyle.px(1.5)
    border.color: onGlass ? Qt.rgba(1, 1, 1, 0.45) : ApStyle.edge
    opacity: enabled ? 1 : 0.4

    Row {
        id: row
        anchors.centerIn: parent
        spacing: ApStyle.px(8)
        ApIcon {
            visible: root.tiled
            anchors.verticalCenter: parent.verticalCenter
            size: ApStyle.px(24)
            symbol: root.symbol
            lamp: root.hot ? "done" : "lit"
        }
        Symbol {
            visible: root.symbol !== "" && !root.tiled
            anchors.verticalCenter: parent.verticalCenter
            name: root.symbol
            size: ApStyle.px(17)
            color: root.fore
            stroke: 1.7
        }
        ApText {
            visible: root.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            kind: "title"
            size: 18
            color: root.fore
            text: root.text
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: root.enabled; onTapped: root.clicked() }
}
