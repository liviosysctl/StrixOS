// Settings › Storage: how full the disk is and with what, the largest folders of the home, the
// trash, the snapshots of the home and the way to the old versions of the system (SettingsUse reads
// all of it). The trash empties here for good, so it asks first.
import QtQuick
import Quickshell
import Strix

SettingsPage {
    id: page

    readonly property var info: use.info
    readonly property int items: page.info ? page.info.trash.items : 0

    status: page.info ? use.bytes(page.info.disk.used) + " of " + use.bytes(page.info.disk.size) + " used" : ""

    function files(place) { Quickshell.execDetached(["nautilus", "--new-window", place]) }

    SettingsUse { id: use; active: page.active }
    Connections {
        target: page.settings
        function onTrashEmptied() { use.again() }
    }

    SettingsGroup {
        note: use.packed ? "Counted unpacked. The disk packs files, so they take a little less than this." : ""
        SettingsShares {
            width: parent.width
            visible: page.info !== null
            readonly property string row: "disk"
            function flash() {}
            parts: use.parts
            size: page.info ? page.info.disk.size : 1
            used: page.info ? page.info.disk.used : 0
            free: page.info ? page.info.disk.free : 0
            measuring: use.measuring
            words: use.bytes
        }
        SettingsEmpty {
            visible: page.info === null
            iconName: "hard-drive"
            title: "Reading the disk"
        }
    }

    SettingsGroup {
        title: "Largest in your home"
        visible: use.largest.length > 0
        Repeater {
            model: use.largest
            SettingsRow {
                required property var modelData
                iconName: "folder"
                title: modelData.name
                link: true
                onPressed: page.files(modelData.path)
                Label { anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; text: use.bytes(modelData.bytes) }
            }
        }
    }

    SettingsGroup {
        title: "Make room"
        SettingsRow {
            row: "trash"
            iconName: "trash-2"
            title: "Trash"
            text: !page.info ? "" : page.items === 0 ? "Empty" : page.items + (page.items === 1 ? " item, " : " items, ") + use.bytes(page.info.trash.bytes)
            Button { text: "Open"; onClicked: page.files("trash:///") }
            Button {
                text: "Empty"
                variant: "danger"
                // Nothing to empty: no button that does nothing
                visible: page.items > 0
                onClicked: page.confirm({
                    title: "Empty the trash?",
                    text: page.items + (page.items === 1 ? " item goes" : " items go") + " for good. Snapshots may still hold earlier versions.",
                    accept: "Empty"
                }, () => page.settings.emptyTrash())
            }
        }
        SettingsRow {
            row: "generations"
            iconName: "layout-grid"
            title: "Old versions of the system"
            text: page.info ? page.info.generations + " installed" : ""
            link: true
            onPressed: page.settings.go("versions", "tidy")
        }
    }

    SettingsGroup {
        title: "Earlier versions of your files"
        SettingsRow {
            row: "snapshots"
            iconName: "history"
            title: "Snapshots of your home"
            text: !page.info ? "" : page.info.snapshots.count === 0 ? "None yet. One is taken every hour."
                : page.info.snapshots.count + " kept, the newest from " + (page.info.snapshots.newest || "").slice(0, 16)
            Button {
                text: "Open"
                enabled: !!page.info && page.info.snapshots.count > 0
                onClicked: page.files("/home/.snapshots")
            }
        }
    }
}
