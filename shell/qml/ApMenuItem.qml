// A line of a menu of Aperture (ApPanel): a word on a bar that fills when it is chosen; a thin
// rule between two groups (`line`).
import QtQuick

Item {
    id: item

    property string text
    property bool line: false
    /// The one the keys or the pointer are on, and the one whose page is open
    property bool chosen: false
    property bool open: false
    property bool able: true
    property bool busy: false
    signal pointed()
    signal pressed()

    height: line ? ApStyle.px(13) : ApStyle.px(36)
    Rectangle { visible: item.line; anchors.centerIn: parent; width: parent.width - ApStyle.px(24); height: ApStyle.line; color: ApStyle.hair }
    Rectangle { visible: !item.line && (item.chosen || item.open); anchors.fill: parent; color: item.chosen && item.able ? ApStyle.blue : ApStyle.paperDeep }
    ApText {
        visible: !item.line
        anchors { left: parent.left; leftMargin: ApStyle.px(12); right: parent.right; verticalCenter: parent.verticalCenter }
        size: 21
        color: item.chosen && item.able ? "white" : ApStyle.cardInk
        opacity: item.able || item.busy ? 1 : 0.4
        text: item.text + (item.busy ? " …" : "")
    }
    HoverHandler { enabled: !item.line; cursorShape: item.able ? Qt.PointingHandCursor : Qt.ArrowCursor; onHoveredChanged: if (hovered) item.pointed() }
    TapHandler { enabled: !item.line; onTapped: item.pressed() }
}
