// Settings › History: what was changed in Settings, newest first and by day, in words (strix-history,
// which notes every change of the files Settings writes). The newest change of each page can be
// undone: its files come back as they were and the desktop reads them again; the undo is a change
// of its own in the list. Older ones would take back what came after them, so they cannot.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

SettingsPage {
    id: page

    property bool active: false
    property var list: []

    /// The changes by day: [{ day, entries }]
    readonly property var days: {
        const out = []
        for (const entry of page.list) {
            const day = Qt.formatDate(new Date(entry.at * 1000), "dddd, d MMMM yyyy")
            let group = out.find(d => d.day === day)
            if (!group) { group = { day: day, entries: [] }; out.push(group) }
            group.entries.push(entry)
        }
        return out
    }

    Process {
        id: read
        command: ["strix-history", "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.list = JSON.parse(text) } catch (e) { page.list = [] } }
        }
    }
    onActiveChanged: if (active) read.running = true

    // A change made meanwhile, or an undo, shows at once
    FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/history/log.json"
        watchChanges: true
        printErrors: false
        onFileChanged: if (page.active) read.running = true
    }

    SettingGroup {
        title: "Changes"
        aside: Pager { id: dayPages; count: page.days.length; per: 4 }
        Label {
            width: parent.width
            wrapMode: Text.WordWrap
            textStyle: "body"
            color: Theme.textMuted
            text: "What was changed in Settings. The newest change of each page can be undone."
        }
        Label {
            visible: page.list.length === 0
            textStyle: "body"
            color: Theme.textFaint
            text: "Nothing changed yet."
        }
        Repeater {
            model: page.days.slice(dayPages.from, dayPages.to)
            Column {
                id: day
                required property var modelData
                width: parent.width
                spacing: Theme.space1
                Label { textStyle: "aside"; color: Theme.textMuted; text: day.modelData.day; topPadding: Theme.space3 }
                Repeater {
                    model: day.modelData.entries
                    SettingRow {
                        required property var modelData
                        width: day.width
                        title: modelData.page + ", " + Qt.formatTime(new Date(modelData.at * 1000), "HH:mm")
                            + (modelData.undoes ? ", undone" : "")
                        text: modelData.lines.join("\n")
                        opacity: modelData.undone ? Theme.dimDisabled : 1
                        Button {
                            visible: modelData.canUndo
                            variant: "quiet"
                            iconName: "undo-2"
                            text: "Undo"
                            onClicked: Quickshell.execDetached(["strix-history", "undo", String(modelData.id)])
                        }
                    }
                }
            }
        }
    }
}
