// A number in a ring, as the slides number what a legend explains: a room of the building, a
// to-do and its box in the corridor. Filled, it is due. With `ticks` it is a key: under the
// pointer it shows the tick it would get, and a press ticks it off.
//   ApRing { number: 3; filled: true; ticks: true; onTicked: … }
import QtQuick
import Aperture

Rectangle {
    id: ring

    property int number: 0
    property real size: 18
    property bool filled: false
    property bool ticks: false
    signal ticked()

    property bool done: false
    readonly property bool dark: filled || done
    readonly property bool checked: ticks && (hover.hovered || done)

    width: ApStyle.px(size)
    height: width
    radius: width / 2
    antialiasing: true
    color: dark ? ApStyle.rule : "transparent"
    border.width: ApStyle.leader
    border.color: ApStyle.rule

    ApText {
        visible: !ring.checked
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -ApStyle.px(ring.size * 0.08)
        kind: "small"
        size: ring.size * 0.61
        font.weight: Font.Bold
        elide: Text.ElideNone
        color: ring.dark ? ApStyle.groundLight : ApStyle.rule
        text: ring.number
    }
    Symbol {
        visible: ring.checked
        anchors.centerIn: parent
        name: "check"
        size: ApStyle.px(ring.size * 0.6)
        stroke: 2
        color: ring.dark ? ApStyle.groundLight : ApStyle.rule
    }
    HoverHandler { id: hover; enabled: ring.ticks; cursorShape: Qt.PointingHandCursor }
    // A moment with the tick before it goes
    TapHandler { enabled: ring.ticks && !ring.done; onTapped: { ring.done = true; leave.start() } }
    Timer { id: leave; interval: 220; onTriggered: ring.ticked() }
}
