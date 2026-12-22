// The first page of Settings: this machine, what needs a look, what is used most as the controls
// themselves, and what was changed last. The list of the pages is beside it, so it is not here.
import QtQuick
import Strix

SettingsPage {
    id: page

    readonly property var picker: page.settings ? page.settings.picker : null

    title: facts.host
    status: page.settings ? page.settings.version + (facts.running !== "" ? " · running for " + facts.running : "") : ""

    SettingsFacts { id: facts; active: page.active }

    // ------------------------------------------------ this machine
    SettingsGroup {
        Item {
            width: parent.width
            height: Math.max(plate.height, words.height) + 2 * Theme.space4

            SettingsPlate {
                id: plate
                x: Theme.space4
                y: Theme.space4
                width: Math.min(248, Math.round(parent.width * 0.4))
                height: Math.round(width * 9 / 16)
                source: Theme.wallpaper()
                name: "Change the picture"
                onClicked: page.settings.go("themes", "")
            }
            Column {
                id: words
                x: plate.x + plate.width + Theme.space5
                anchors.verticalCenter: plate.verticalCenter
                width: parent.width - x - Theme.space4
                spacing: Theme.space3
                SettingsFact { width: parent.width; label: "Processor"; value: facts.processor }
                SettingsFact { width: parent.width; label: "Memory"; value: facts.memory; share: facts.memoryShare }
                SettingsFact { width: parent.width; label: "Disk"; value: facts.disk; share: facts.diskShare }
            }
        }
    }

    // ------------------------------------------------ what needs a look: only what is so
    SettingsGroup {
        title: "Needs a look"
        visible: facts.notes.length > 0
        Repeater {
            model: facts.notes
            SettingsRow {
                required property var modelData
                iconName: modelData.icon
                title: modelData.title
                text: modelData.text
                link: true
                onPressed: page.settings.go(modelData.page, modelData.row)
            }
        }
    }

    // ------------------------------------------------ used most
    SettingsQuick {
        width: parent.width
        active: page.active
        settings: page.settings
    }

    // ------------------------------------------------ changed last
    SettingsChanges { id: log; active: page.active }
    SettingsGroup {
        title: "Changed last"
        visible: !!log.list && log.list.length > 0
        aside: Button { variant: "quiet"; text: "All changes"; onClicked: page.settings.go("history", "") }
        Repeater {
            model: (log.list || []).slice(0, 3)
            SettingsChange {
                required property var modelData
                changes: log
                entry: modelData
            }
        }
    }
}
