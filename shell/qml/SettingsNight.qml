// The night light (strix-nightlight) as a row: warmer colours from 20:00 to 7:00, or by hand. On
// Display and on the first page of Settings.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsSwitch {
    id: root

    property bool active: false
    property bool on: false

    row: "night-light"
    title: "Night light"
    text: "Warmer colours, by itself from 20:00 to 7:00"
    checked: root.on
    onToggled: on => {
        root.on = on
        Quickshell.execDetached(["strix-nightlight", on ? "on" : "off"])
    }
    onActiveChanged: if (active) read.running = true
    Component.onCompleted: if (active) read.running = true

    below: Process {
        id: read
        command: ["strix-nightlight", "state"]
        stdout: StdioCollector { onStreamFinished: root.on = text.trim() === "on" }
    }
}
