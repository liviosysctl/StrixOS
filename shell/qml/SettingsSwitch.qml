// A setting that is on or off, at once: a press anywhere on the row turns it.
//   SettingsSwitch { row: "clock"; title: "Clock on the desktop"; checked: Desktop.clock; onToggled: on => Desktop.set("clock", on) }
import QtQuick
import Strix

SettingsRow {
    id: root

    property bool checked: false
    /// It cannot be turned just now; `text` says why
    property bool fixed: false
    signal toggled(bool on)

    function turned() {
        Sounds.switched(sw.checked)
        root.toggled(sw.checked)
        settle.restart()
    }

    pressable: !root.fixed
    onPressed: { sw.toggle(); root.turned() }

    Switch {
        id: sw
        look: "bar"
        checked: root.checked
        enabled: !root.fixed
        Accessible.name: root.title
        onToggled: root.turned()
    }
    // What the service made of it is what counts: refused, the switch goes back
    Timer {
        id: settle
        interval: 2500
        onTriggered: if (sw.checked !== root.checked) sw.checked = Qt.binding(() => root.checked)
    }
}
