// Settings › Printers: the printers CUPS knows (strix-printers) and which one prints by default.
// Printers on the network that speak IPP come by themselves; others, and the queue of one, are in
// the printer settings of CUPS (system-config-printer).
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    /// null until they were read
    property var printers: null
    readonly property var usual: (page.printers || []).find(p => p.default) || null
    status: !page.printers ? "" : page.usual ? "Prints on " + page.usual.name.replace(/_/g, " ") : page.printers.length === 0 ? "No printer" : "No default printer"

    onActiveChanged: if (active) list.running = true

    Process {
        id: list
        command: ["strix-printers", "list"]
        stdout: StdioCollector { onStreamFinished: { try { page.printers = JSON.parse(text) } catch (e) { page.printers = [] } } }
    }
    Process {
        id: choose
        onExited: list.running = true
    }
    // A printer that comes or goes on the network shows up without opening the page again
    Timer { interval: 5000; repeat: true; running: page.active; onTriggered: list.running = true }

    SettingsGroup {
        title: "Printers"
        visible: page.printers !== null
        Repeater {
            model: page.printers || []
            SettingsRow {
                required property var modelData
                required property int index
                // The default one; without one, the first that could be it
                row: modelData.default || index === 0 && !page.printers.some(p => p.default) ? "printer" : ""
                iconName: "file-text"
                title: modelData.name.replace(/_/g, " ")
                text: (modelData.state === "printing" ? "Printing" : modelData.state === "off" ? "Turned off" : "Ready") + (modelData.default ? " · Default" : "")
                Button {
                    visible: !modelData.default
                    text: "Make default"
                    onClicked: {
                        choose.command = ["strix-printers", "default", modelData.name]
                        choose.running = true
                    }
                }
            }
        }
        SettingsEmpty {
            visible: (page.printers || []).length === 0
            iconName: "file-text"
            standsFor: ["printer"]
            title: "No printer found"
            text: "Turn on a printer in this network and it shows up here by itself. One on a cable is added in the printer settings."
        }
    }
    SettingsGroup {
        SettingsRow {
            row: "printer-settings"
            title: "Printer settings"
            text: "Add a printer by hand, and see what waits to be printed"
            link: true
            onPressed: Quickshell.execDetached(["system-config-printer"])
        }
    }
}
