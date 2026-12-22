// A button of a menu of Aperture (ApPanel).
import QtQuick

Rectangle {
    id: button
    property string text
    property bool main: false
    signal clicked()
    width: word.implicitWidth + ApStyle.px(32)
    height: ApStyle.px(38)
    opacity: enabled ? 1 : 0.45
    color: hover.hovered ? ApStyle.blue : main ? ApStyle.slate : ApStyle.paperDeep
    ApText { id: word; anchors.centerIn: parent; size: 20; elide: Text.ElideNone; color: hover.hovered || button.main ? "white" : ApStyle.cardInk; text: button.text }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: button.clicked() }
}
