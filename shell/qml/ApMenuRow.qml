// A line of a dialog of Aperture (ApPanel), as in the options of Portal 2: light letters, and a
// black bar over its whole length under the one that is chosen. At its end stands a value, or a
// slider that only shows how much (`share`, 0 to 1).
import QtQuick

Item {
    id: row

    property string text
    property string value
    property real share: -1
    /// The keys or the pointer are on it, and its page is open
    property bool chosen: false
    property bool open: false
    property bool able: true
    /// It can be chosen at all
    property bool choice: false
    property real inset: ApStyle.px(14)
    signal pointed()
    signal pressed()

    readonly property color ink: chosen && able ? "#f0f0f0" : able ? "black" : "#8c8c8c"
    height: ApStyle.px(35)
    Rectangle { visible: row.chosen && row.able || row.open; anchors.fill: parent; color: row.chosen && row.able ? Qt.rgba(0, 0, 0, 0.94) : Qt.rgba(0, 0, 0, 0.12) }
    ApText {
        id: word
        anchors { left: parent.left; leftMargin: row.inset; right: end.left; rightMargin: ApStyle.px(8); verticalCenter: parent.verticalCenter }
        size: 22
        font.weight: Font.Light
        color: row.ink
        text: row.text
    }
    ApText {
        id: end
        anchors { right: bar.visible ? bar.left : parent.right; rightMargin: row.inset; verticalCenter: parent.verticalCenter }
        size: 22
        font.weight: Font.Light
        color: row.ink
        elide: Text.ElideNone
        text: row.value
    }
    Rectangle {
        id: bar
        visible: row.share >= 0
        anchors { right: parent.right; rightMargin: row.inset; verticalCenter: parent.verticalCenter }
        width: ApStyle.px(110)
        height: ApStyle.px(9)
        color: "#969696"
        Rectangle { width: parent.width * Math.max(0, Math.min(1, row.share)); height: parent.height; color: row.share > 0.9 ? ApStyle.orangeText : "black"; Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutQuad } } }
    }
    HoverHandler { enabled: row.choice; cursorShape: row.able ? Qt.PointingHandCursor : Qt.ArrowCursor; onHoveredChanged: if (hovered) row.pointed() }
    TapHandler { enabled: row.choice; onTapped: row.pressed() }
}
