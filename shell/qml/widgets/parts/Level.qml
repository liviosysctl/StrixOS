// A value to be pulled (volume): the line of the track (Scrub), not the accent of the design system's
// Slider, which a desktop would show all day.
//   Level { value: audio.volume; onMoved: audio.volume = value; Accessible.name: "Volume" }
import QtQuick
import QtQuick.Templates as T
import Strix

T.Slider {
    id: control

    implicitWidth: 136
    implicitHeight: Theme.control
    hoverEnabled: true
    opacity: enabled ? 1 : Theme.dimDisabled
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Item {
        Rectangle {
            y: Math.round((parent.height - height) / 2)
            width: control.width
            height: 2
            radius: 1
            color: Theme.alpha(Theme.text, 0.25)
            Rectangle { width: control.visualPosition * parent.width; height: parent.height; radius: 1; color: Theme.text }
        }
        FocusRing { target: control }
    }
    handle: Rectangle {
        x: control.visualPosition * (control.width - width)
        y: Math.round((control.height - height) / 2)
        width: Theme.space1
        height: Theme.space3
        radius: 2
        color: Theme.text
        scale: control.pressed ? 1.3 : control.hovered ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durFast } }
    }
}
