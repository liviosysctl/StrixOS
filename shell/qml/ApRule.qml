// The rule under the first words of a note of Aperture's slide (ApHead). Where the words open a
// slide of their own it says so while the pointer is on them (`opens`): it grows heavier, as the
// line one writes on does, and the word for it stands at its end.
//   ApRule { y: 40; width: 400; opens: hover.hovered }
import QtQuick

Item {
    id: rule

    property bool opens: false

    height: ApStyle.leader
    Rectangle { width: parent.width; height: rule.opens ? 2 * ApStyle.leader : ApStyle.leader; antialiasing: true; color: ApStyle.rule }
    ApText {
        anchors { right: parent.right; bottom: parent.top; bottomMargin: ApStyle.px(3) }
        visible: opacity > 0
        opacity: rule.opens ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(120) } }
        kind: "label"
        elide: Text.ElideNone
        text: "Open"
    }
}
