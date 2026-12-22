// A button with a sign only, that says what it does when the pointer rests on it.
import QtQuick
import Strix

IconButton {
    id: root

    property string what
    /// A sign the design system has not (Glyph)
    property string sign

    Accessible.name: what
    Glyph { visible: root.sign !== ""; anchors.centerIn: parent; name: root.sign; color: root.hovered ? Theme.text : Theme.textMuted }
    ToolTip { visible: root.hovered && root.what !== ""; text: root.what }
}
