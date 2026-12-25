// A key on the slide of Aperture, as the investment slides would have one: a word and nothing
// around it. In a note or a card it is a short word in the bold slanted face of the first words
// (`Deny`, `Approve`, `Thanks`), in the ink of what it stands in, and a hairline runs under it
// while the pointer is on it. Stamped into the bezel (`stamp`) it is a word of small spaced
// capitals in the light grey of what is stamped there, lighter under the pointer; `lamp` puts
// the lamp of the bezel before it: the cyan of the house when it is "on", grey when "off",
// breathing in blue while it is "now". A `quiet` key stays faint until the pointer comes near
// (`near`).
//   ApButton { text: "Approve"; onClicked: … }
//   ApButton { stamp: true; text: "Arrange"; quiet: true; near: band.hovered; onClicked: … }
import QtQuick
import Aperture

Item {
    id: root

    property string text
    property bool stamp: false
    /// "", "on", "off" or "now"
    property string lamp: ""
    /// The size of the word, in units
    property real size: stamp ? 13 : 19
    /// The one of several that is meant: the line stands under it from the start
    property bool main: false
    /// The ink of the word, where it stands on something else than the slide
    property color ink: ApStyle.ink
    /// Faint until the pointer is near it or on it
    property bool quiet: false
    property bool near: false
    signal clicked()

    readonly property bool hot: hover.hovered && enabled
    readonly property bool pressable: text !== ""

    implicitHeight: stamp ? ApStyle.px(22) : ApStyle.px(30)
    implicitWidth: row.width + ApStyle.px(4)
    opacity: !enabled ? 0.35 : quiet && !near && !hot ? 0.55 : 1
    Behavior on opacity { NumberAnimation { duration: ApStyle.ms(180); easing.type: Easing.OutCubic } }
    transform: Translate { y: tap.pressed ? ApStyle.px(1) : 0 }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        x: ApStyle.px(2)
        spacing: ApStyle.px(8)
        // The lamp of the bezel, round as the indicator lights of the test chambers
        Rectangle {
            id: light
            visible: root.lamp !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: ApStyle.px(7)
            height: width
            radius: width / 2
            color: root.lamp === "on" ? ApStyle.theme : root.lamp === "now" ? ApStyle.blue : ApStyle.stampOff
            SequentialAnimation on opacity {
                running: root.lamp === "now" && root.visible && !ApStyle.calm
                loops: Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { to: 0.3; duration: 450 }
                NumberAnimation { to: 1; duration: 450 }
            }
        }
        ApText {
            id: word
            anchors.verticalCenter: parent.verticalCenter
            kind: root.stamp ? "label" : "title"
            size: root.size
            font.letterSpacing: root.stamp ? ApStyle.px(1.6) : 0
            color: root.stamp ? (root.hot ? ApStyle.pale : ApStyle.stamp) : root.ink
            elide: Text.ElideNone
            text: root.text
            Behavior on color { ColorAnimation { duration: ApStyle.ms(120) } }
            Rectangle {
                visible: !root.stamp && (root.hot || root.main)
                anchors { left: parent.left; right: parent.right; top: parent.baseline; topMargin: ApStyle.px(3) }
                height: root.hot && root.main ? 2 * ApStyle.leader : ApStyle.leader
                color: root.ink
            }
        }
    }
    HoverHandler { id: hover; enabled: root.pressable; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: root.enabled && root.pressable; onTapped: root.clicked() }
}
