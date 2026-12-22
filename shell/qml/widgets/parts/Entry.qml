// A line of a list in a widget: a word at the left, its value at the right and, when it is a share
// of something, a thin line under both that is as long as the share. Lines are 24 high, so lists of
// neighbours run on together.
import QtQuick
import Strix

Item {
    id: root

    property string text
    property string value
    /// A word in front of the value, quieter
    property string detail
    /// NaN, or a share from 0 to 1
    property real share: NaN
    property string iconName
    property color iconColor: Theme.textMuted
    /// Keeps the room of the sign also without one, beside lines that have it
    property bool indented: iconName !== ""
    property color color: Theme.text
    property color valueColor: Theme.textMuted
    property string textStyle: "body"
    /// A press does something
    property bool presses: false
    signal pressed()

    implicitWidth: 136
    implicitHeight: 24

    Rectangle {
        visible: root.presses
        anchors { fill: parent; leftMargin: -Theme.space2; rightMargin: -Theme.space2 }
        radius: Theme.radiusSm
        color: Theme.alpha(Theme.text, tap.pressed ? 0.12 : over.hovered ? 0.07 : 0)
        Behavior on color { ColorAnimation { duration: Theme.durFast } }
    }
    HoverHandler { id: over; enabled: root.presses; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: root.presses; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.pressed() }
    Accessible.role: root.presses ? Accessible.Button : Accessible.StaticText
    Accessible.name: root.text + (root.value !== "" ? ", " + root.value : "")
    Accessible.onPressAction: if (root.presses) root.pressed()

    Glyph {
        id: icon
        visible: root.iconName !== ""
        anchors.verticalCenter: name.verticalCenter
        name: root.iconName
        size: 14
        color: root.iconColor
    }
    Label {
        id: name
        x: root.indented ? icon.width + Theme.space2 : 0
        width: parent.width - x - (root.value !== "" ? end.width + Theme.space2 : 0) - (more.visible ? more.width + Theme.space2 : 0)
        height: isNaN(root.share) ? parent.height : parent.height - 4
        elide: Text.ElideRight
        text: root.text
        textStyle: root.textStyle
        color: root.color
    }
    Label {
        id: more
        visible: root.detail !== ""
        anchors { right: end.left; rightMargin: root.value !== "" ? Theme.space2 : 0; verticalCenter: name.verticalCenter }
        text: root.detail
        textStyle: "caption"
        color: Theme.textMuted
    }
    Label {
        id: end
        anchors { right: parent.right; verticalCenter: name.verticalCenter }
        text: root.value
        textStyle: "value"
        color: root.valueColor
    }
    Rectangle { visible: !isNaN(root.share); anchors.bottom: parent.bottom; width: parent.width; height: Theme.lineHair; color: Theme.alpha(Theme.text, 0.14) }
    // Whole pixels and no glide: a bar that follows a measurement would move all the time
    Rectangle {
        visible: !isNaN(root.share)
        anchors.bottom: parent.bottom
        width: isNaN(root.share) ? 0 : Math.max(2, Math.round(parent.width * Math.max(0, Math.min(1, root.share))))
        height: Theme.lineBold
        radius: 1
        color: Theme.text
    }
}
