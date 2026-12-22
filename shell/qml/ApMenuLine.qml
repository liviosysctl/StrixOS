// A line of the menu of a container (ApPanel), as the main menu of Portal 2 has them: a word in
// capitals on the ground itself, with nothing around it, grey until it is the one that is
// chosen; then it stands in full ink on a bar one hardly sees. `end` stands small at its end.
//   ApMenuLine { text: "Restart"; chosen: at === 3; onPressed: … }
import QtQuick

Item {
    id: line

    property string text
    property string end
    property bool chosen: false
    property bool able: true
    /// A list of days and names is no menu: smaller, and as it is written
    property bool plain: false
    signal pointed()
    signal pressed()

    height: ApStyle.px(plain ? 38 : 48)
    Rectangle { visible: line.chosen && line.able; anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.07) }
    ApText {
        anchors { left: parent.left; leftMargin: ApStyle.px(14); right: small.left; rightMargin: ApStyle.px(8); verticalCenter: parent.verticalCenter }
        size: line.plain ? 23 : 33
        font.capitalization: line.plain ? Font.MixedCase : Font.AllUppercase
        color: line.chosen && line.able ? "#08090c" : ApStyle.slate
        opacity: line.able ? 1 : 0.4
        text: line.text
    }
    ApText {
        id: small
        anchors { right: parent.right; rightMargin: ApStyle.px(14); verticalCenter: parent.verticalCenter }
        size: 18
        color: ApStyle.inkSoft
        elide: Text.ElideNone
        text: line.end
    }
    HoverHandler { cursorShape: line.able ? Qt.PointingHandCursor : Qt.ArrowCursor; onHoveredChanged: if (hovered) line.pointed() }
    TapHandler { onTapped: line.pressed() }
}
