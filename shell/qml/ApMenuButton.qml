// A button under a dialog of Aperture (ApPanel), as Portal 2 sets them under its own: a small
// plate with its word in capitals, lit blue while it is pressed. The pictures are those of the
// owner's own game (ApertureAssets, ui.sh); without them it is a plain plate.
//   ApMenuButton { text: "Restart"; onClicked: … }
import QtQuick

Item {
    id: button

    property string text
    signal clicked()

    readonly property bool hot: hover.hovered && enabled
    width: word.implicitWidth + ApStyle.px(38)
    height: ApStyle.px(28)
    opacity: enabled ? 1 : 0.45
    Image {
        anchors.fill: parent
        visible: ApStyle.tiled
        source: ApStyle.tiled ? ApStyle.picture(tap.pressed ? "button-press" : button.hot ? "button-over" : "button") : ""
        fillMode: Image.Stretch
    }
    Rectangle {
        anchors.fill: parent
        color: ApStyle.tiled ? "transparent" : tap.pressed ? "#8fc3df" : button.hot ? "#e4e4e4" : "#a4a6a8"
        border.width: tap.pressed ? 0 : ApStyle.line
        border.color: button.hot ? "#b4b4b4" : "#828282"
    }
    ApText { id: word; anchors.centerIn: parent; size: 21; font.weight: Font.Bold; font.capitalization: Font.AllUppercase; elide: Text.ElideNone; color: "black"; text: button.text }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (button.hot) ApStage.sound("menu-focus") }
    TapHandler { id: tap; onTapped: button.clicked() }
}
