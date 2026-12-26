// Settings › History: what was changed in Settings, newest first and by day, in words. The newest
// change of each page can be undone (SettingsChanges); the undo is a change of its own in the list.
import QtQuick
import Strix

SettingsPage {
    id: page

    /// Days shown at first; the button adds as many again
    property int most: 5
    /// The changes by day: [{ day, entries }]
    readonly property var days: {
        const today = new Date()
        const yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1)
        const out = []
        for (const entry of log.list || []) {
            const at = new Date(entry.at * 1000)
            const day = at.toDateString() === today.toDateString() ? "Today"
                : at.toDateString() === yesterday.toDateString() ? "Yesterday"
                : Qt.formatDate(at, at.getFullYear() === today.getFullYear() ? "dddd, d MMMM" : "d MMMM yyyy")
            let group = out.find(d => d.day === day)
            if (!group) { group = { day: day, entries: [] }; out.push(group) }
            group.entries.push(entry)
        }
        return out
    }

    status: page.days.length > 0 ? "The newest change of each page can be undone" : ""
    onActiveChanged: if (active) page.most = 5

    SettingsChanges { id: log; active: page.active }

    SettingsWait { visible: log.list === null; width: parent.width; text: "Reading what was changed"; rows: 4 }
    SettingsBlank {
        visible: log.list !== null && log.list.length === 0
        title: "Nothing changed yet"
        text: "What you change in Settings is listed here, and can be undone."
    }
    Repeater {
        model: page.days.slice(0, page.most)
        SettingsGroup {
            id: day
            required property var modelData
            title: modelData.day
            Repeater {
                model: day.modelData.entries
                SettingsChange {
                    required property var modelData
                    changes: log
                    entry: modelData
                    dated: true
                }
            }
        }
    }
    Button {
        visible: page.days.length > page.most
        text: "Earlier days"
        onClicked: page.most += 5
    }
}
