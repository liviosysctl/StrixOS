// Settings › Storage: how full the disk is and with what, the largest folders of the home, the
// trash, the snapshots of the home and the way to the old versions of the system (SettingsUse reads
// all of it). The trash empties here for good, so its button is held.
import QtQuick
import Quickshell
import Strix

SettingsPage {
    id: page

    readonly property var info: use.info
    readonly property int items: page.info ? page.info.trash.items : 0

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
        WaitRows {
            visible: page.info === null && !use.failed
            width: parent.width
            text: "Reading the disk"
        }
        SettingsRow {
            visible: use.failed
            title: "The disk could not be read"
            text: "Only its figures are missing, nothing on it has changed."
            problem: true
            last: true
            Button { text: "Try again"; onClicked: use.again() }
        }
    }

    SettingsGroup {
        title: "Largest in your home"
        visible: use.largest.length > 0
        Repeater {
            model: use.largest
            SettingsRow {
                required property var modelData
                title: modelData.name
                link: true
                value: use.bytes(modelData.bytes)
                onPressed: page.files(modelData.path)
            }
        }
    }

    SettingsGroup {
        title: "Make room"
        SettingsRow {
            row: "trash"
            title: "Trash"
            text: page.items > 0 ? "Emptied, it is gone for good. Snapshots may still hold earlier versions." : ""
            value: !page.info ? "" : page.items === 0 ? "Empty" : page.items + (page.items === 1 ? " item, " : " items, ") + use.bytes(page.info.trash.bytes)
            Button { text: "Open"; onClicked: page.files("trash:///") }
            HoldButton {
                text: "Hold to empty"
                done: "Emptied"
                // Nothing to empty: no button that does nothing. It stays until it has said what it did
                visible: page.items > 0 || finished
                onHeld: page.settings.emptyTrash()
            }
        }
        SettingsRow {
            row: "generations"
            title: "Old versions of the system"
            value: page.info ? page.info.generations + " installed" : ""
            link: true
            onPressed: page.settings.go("versions", "tidy")
        }
    }

    SettingsGroup {
        title: "Earlier versions of your files"
        SettingsRow {
            row: "snapshots"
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
