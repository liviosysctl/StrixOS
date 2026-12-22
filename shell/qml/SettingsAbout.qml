// Settings › About: the owl, what this machine is and what runs on it, to copy for a report, the
// welcome once more, and the frame times of the shell.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property string kernel: ""
    property string graphics: ""

    readonly property var lines: [
        { label: "Machine", value: facts.host },
        { label: "Version", value: page.settings ? page.settings.version : "" },
        { label: "Processor", value: facts.processor },
        { label: "Graphics", value: page.graphics },
        { label: "Memory", value: facts.memory },
        { label: "Disk", value: facts.disk },
        { label: "Kernel", value: page.kernel },
        { label: "Running for", value: facts.running }
    ].filter(l => l.value !== "")

    status: page.settings ? page.settings.version : ""
    aside: Button {
        iconName: copied.running ? "check" : "copy"
        text: copied.running ? "Copied" : "Copy these facts"
        onClicked: {
            Quickshell.clipboardText = page.lines.map(l => l.label + ": " + l.value).join("\n")
            copied.restart()
        }
    }
    Timer { id: copied; interval: 1600 }

    SettingsFacts { id: facts; active: page.active }
    onActiveChanged: if (active && page.graphics === "") cards.running = true
    FileView { path: "/proc/sys/kernel/osrelease"; printErrors: false; onLoaded: page.kernel = "Linux " + text().trim() }
    Process {
        id: cards
        command: ["lspci", "-mm"]
        stdout: StdioCollector {
            onStreamFinished: {
                // Slot "VGA compatible controller" "NVIDIA Corporation" "AD104 [GeForce RTX 4070]"
                page.graphics = text.split("\n").filter(l => /"(VGA|3D|Display)[^"]*"/.test(l)).map(l => {
                    const words = l.match(/"[^"]*"/g).map(w => w.slice(1, -1))
                    const name = /\[([^\]]+)\]\s*$/.exec(words[2] || "")
                    return (words[1] || "").split(/[\s,]/)[0] + " " + (name ? name[1] : words[2] || "")
                }).join(", ")
            }
        }
    }

    SettingsGroup {
        Item {
            width: parent.width
            height: owl.height + 2 * Theme.space5
            // The owl in the colours of the theme; a press makes it blink
            Owl {
                id: owl
                x: Theme.space5
                y: Theme.space5
                dir: Quickshell.env("STRIX_LOGOS") || ""
                width: 96
                height: 96
                TapHandler { onTapped: owl.blink() }
            }
            Wordmark { x: owl.x + owl.width + Theme.space5; anchors.verticalCenter: owl.verticalCenter }
        }
        Column {
            readonly property string row: "version"
            function flash() {}
            width: parent.width
            bottomPadding: Theme.space4
            Repeater {
                model: page.lines
                Item {
                    id: line
                    required property var modelData
                    x: Theme.space5
                    width: parent.width - 2 * x
                    height: Theme.space6
                    Label { anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; text: line.modelData.label }
                    Label {
                        x: 96 + Theme.space5
                        width: parent.width - x
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: line.modelData.value
                    }
                }
            }
        }
    }

    SettingsGroup {
        title: "Shell"
        SettingsRow {
            row: "welcome"
            title: "Welcome"
            text: "The steps of the first login once more"
            Button {
                text: "Open"
                onClicked: {
                    page.settings.open = false
                    Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "welcome", "open"])
                }
            }
        }
        SettingsSwitch {
            row: "frames"
            title: "Frame times"
            text: "How long each picture of the shell takes, at the bottom left, to find what stutters"
            checked: Frames.shown
            onToggled: on => Frames.shown = on
        }
    }
}
