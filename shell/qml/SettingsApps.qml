// Settings › Default apps: which app opens links, text, folders, pictures, video, music, PDFs and
// archives (strix-defaults). A choice goes into the person's mimeapps.list and counts at once for
// xdg-open, Files, the browser key and every app that opens something.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property bool active: false
    property var kinds: []
    property string error: ""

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

    function choose(kind, app) {
        page.error = ""
        set.command = ["strix-defaults", "set", kind, app]
        set.running = true
    }

    // Each kind is a row with its apps side by side, the one in use marked; a kind only one app
    // can open names it and offers nothing to choose. Two groups, so the page has two columns.
    component Kinds: SettingGroup {
        id: group
        property var kinds: []
        Repeater {
            model: group.kinds
            SettingRow {
                id: kind
                required property var modelData
                width: parent.width
                title: modelData.title
                text: modelData.apps.length === 1 ? "Only this app can open it" : ""
                Segmented {
                    visible: kind.modelData.apps.length > 1
                    model: kind.modelData.apps.map(a => a.name)
                    currentIndex: Math.max(0, kind.modelData.apps.findIndex(a => a.id === kind.modelData.current))
                    onActivated: index => {
                        const app = kind.modelData.apps[index]
                        if (app.id !== kind.modelData.current) page.choose(kind.modelData.kind, app.id)
                    }
                }
                Label {
                    visible: kind.modelData.apps.length === 1
                    text: kind.modelData.apps.length === 1 ? kind.modelData.apps[0].name : ""
                    textStyle: "label"
                    color: Theme.textMuted
                }
            }
        }
    }

    readonly property var offered: page.kinds.filter(k => k.apps.length > 0)
    readonly property var media: ["images", "video", "music", "pdf"]

    Kinds {
        title: "Links and files"
        kinds: page.offered.filter(k => page.media.indexOf(k.kind) < 0)
        Label {
            visible: page.error !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "caption"
            color: Theme.error
            text: page.error
        }
    }
    Kinds {
        title: "Pictures and sound"
        visible: kinds.length > 0
        kinds: page.offered.filter(k => page.media.indexOf(k.kind) >= 0)
    }
}
