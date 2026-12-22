// Settings › Default apps: which app opens links, text, folders, pictures, video, music, PDFs and
// archives (strix-defaults). A choice goes into the person's mimeapps.list and counts at once for
// xdg-open, Files, the browser key and every app that opens something.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    /// null until they were read
    property var kinds: null
    property string error: ""
    /// As Search calls them (settings.toml); the service names what they open
    readonly property var titles: ({ browser: "Browser", editor: "Text editor", files: "File manager", images: "Picture viewer", video: "Video player", music: "Music player", pdf: "PDF viewer", archives: "Archive manager" })
    readonly property var symbols: ({ browser: "globe", editor: "file-text", files: "folder", images: "image", video: "play", music: "music", pdf: "book-open", archives: "package", mail: "inbox", terminal: "square-terminal" })

    onActiveChanged: if (active) list.running = true

    Process {
        id: list
        command: ["strix-defaults", "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.kinds = JSON.parse(text) } catch (e) { page.kinds = [] } }
        }
    }
    Process {
        id: set
        stderr: StdioCollector { onStreamFinished: page.error = text.trim() }
        onExited: list.running = true
    }

    /// The apps of a kind, each name once: an app may bring a second entry for its web apps. The one
    /// in use stands for its name
    function offered(kind) {
        const out = []
        for (const app of kind.apps) {
            const at = out.findIndex(a => a.name === app.name)
            if (at < 0) out.push(app)
            else if (app.id === kind.current) out[at] = app
        }
        return out
    }

    SettingsGroup {
        note: "Counts for every app that opens something for you."
        SettingsRow {
            visible: page.error !== ""
            iconName: "circle-alert"
            title: "Not changed"
            text: page.error
            problem: true
        }
        Repeater {
            model: (page.kinds || []).filter(k => k.apps.length > 0)
            SettingsRow {
                id: kind
                required property var modelData
                readonly property var apps: page.offered(modelData)
                row: modelData.kind
                iconName: page.symbols[modelData.kind] || "app-window"
                title: page.titles[modelData.kind] || modelData.title
                SettingsChoice {
                    least: 200
                    visible: kind.apps.length > 1
                    model: kind.apps.map(a => a.name)
                    currentIndex: kind.apps.findIndex(a => a.id === kind.modelData.current)
                    onActivated: index => {
                        page.error = ""
                        set.command = ["strix-defaults", "set", kind.modelData.kind, kind.apps[index].id]
                        set.running = true
                    }
                }
                Label {
                    visible: kind.apps.length === 1
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.textMuted
                    text: kind.apps.length === 1 ? kind.apps[0].name : ""
                }
            }
        }
        SettingsEmpty {
            visible: page.kinds !== null && page.kinds.length === 0
            iconName: "layout-grid"
            title: "The apps could not be read"
            text: "Close this page and open it again."
        }
    }
}
