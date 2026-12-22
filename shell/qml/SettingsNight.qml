// The night light (strix-nightlight) as a row: by hand, how warm it is, and the hours it is on by
// itself. On Display and, only as a switch, on the first page of Settings.
import QtQuick
import Strix

SettingsSwitch {
    id: root

    property bool active: false
    /// With the warmth and the hours under it
    property bool whole: false

    row: "night-light"
    title: "Night light"
    text: "Warmer colours, " + (NightLight.own ? "by the hours of your own hyprsunset.conf" : "by itself from " + NightLight.from + " to " + NightLight.to)
    checked: NightLight.on
    onToggled: on => NightLight.turn(on)
    onActiveChanged: if (active) NightLight.refresh()
    Component.onCompleted: if (active) NightLight.refresh()

    below: Loader {
        width: parent.width
        active: root.whole
        visible: active
        sourceComponent: NightSettings {}
    }
}
