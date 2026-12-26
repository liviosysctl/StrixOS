// The night light in the dock: a right click on the moon. How warm it is, the switch, and what
// NightSettings has.
import QtQuick
import Strix

QuickPanel {
    id: root

    readonly property Item first: settings.first

    reading: String(NightLight.warmth)
    unit: "K"
    caption: "Night light, " + (NightLight.own ? NightLight.on ? "on" : "off" : NightLight.on ? "until " + NightLight.to : "from " + NightLight.from)
    aside: Switch {
        look: "bar"
        checked: NightLight.on
        Accessible.name: "Night light"
        onToggled: {
            Sounds.switched(checked)
            NightLight.turn(checked)
            checked = Qt.binding(() => NightLight.on)
        }
    }

    Item {
        width: parent.width
        height: settings.height + Theme.space2
        NightSettings {
            id: settings
            told: false
            x: Theme.space2
            width: parent.width - 2 * Theme.space2
        }
    }
}
