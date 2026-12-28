// Settings › Storage: how full the disk is and with what, the largest folders of the home, the
// trash, the snapshots of the home and the way to the old versions of the system (SettingsUse reads
// all of it). The trash empties here for good, so its button is held.
// With more than one disk one of them is chosen beside the title. What is not on that of the system
// (SettingsFolders) has its largest folders and its own trash here, if there is one. The address of a
// disk is the row "disk:" and where it is mounted; every other row is about the system.
import QtQuick
import Quickshell
import Strix

SettingsPage {
    id: page

    readonly property var info: use.info
    readonly property int items: page.info ? page.info.trash.items : 0
    readonly property var disks: page.info ? page.info.disks : []
    /// Where the disk that is looked at is mounted
    property string at: "/"
    readonly property bool other: page.at !== "/"
    /// { size, used, free } of it, null until it was read
    readonly property var disk: !page.info ? null : !page.other ? page.info.disk : page.disks.find(d => d.path === page.at) || null

    function files(place) { Quickshell.execDetached(["nautilus", "--new-window", place]) }

    function held(trash) { return trash.items === 0 ? "Empty" : trash.items + (trash.items === 1 ? " item, " : " items, ") + use.bytes(trash.bytes) }

    /// The row that is asked for says which disk
    function arrive() {
        const row = page.settings && page.settings.page === "storage" ? page.settings.row : ""
        if (row === "" || row === "disks") return
        page.at = row.startsWith("disk:") ? row.slice(5) : "/"
        // It may have come since the disks were read
        if (page.info && !page.disk) use.again()
    }
    Component.onCompleted: arrive()
    onInfoChanged: {
        if (!page.info) return
        // Asked of the answer itself: what is bound to it may not have followed yet
        const there = page.info.disks.map(d => d.path)
        folders.keep(there)
        // Pulled out while it was looked at
        if (there.indexOf(page.at) < 0) page.at = "/"
    }

    SettingsUse { id: use; active: page.active }
    SettingsFolders { id: folders; active: page.active; path: page.other && page.disk ? page.at : "" }
    Connections {
        target: page.settings
        function onTrashEmptied() { use.again() }
        function onAskedChanged() { page.arrive() }
    }

    aside: page.disks.length > 1 ? choice : null
    Component {
        id: choice
        Row {
            id: both
            readonly property int now: page.disks.findIndex(d => d.path === page.at)
            // Many disks or long names: a list, or the title had no room
            readonly property bool wide: page.disks.length > 4 || beside.implicitWidth > page.width * 0.55
            SettingsSegments {
                id: beside
                visible: !both.wide
                model: page.disks.map(d => d.name)
                currentIndex: both.now
                Accessible.name: "Disk"
                onActivated: index => page.at = page.disks[index].path
            }
            SettingsChoice {
                visible: both.wide
                model: page.disks.map(d => ({ text: d.name, detail: use.bytes(d.free) + " free" }))
                currentIndex: both.now
                Accessible.name: "Disk"
                onTaken: index => page.at = page.disks[index].path
            }
        }
    }

    SettingsGroup {
        note: (page.other ? page.disk !== null && folders.bytes > page.disk.used * 1.02 : use.packed) ? "Counted unpacked. The disk packs files, so they take a little less than this." : ""
        SettingsShares {
            width: parent.width
            visible: page.disk !== null
            readonly property string row: page.other ? "disk:" + page.at : "disk"
            readonly property var standsFor: ["disks"]
            function flash() {}
            parts: page.other ? [] : use.parts
            size: page.disk ? page.disk.size : 1
            used: page.disk ? page.disk.used : 0
            free: page.disk ? page.disk.free : 0
            measuring: page.other ? folders.measuring : use.measuring
            words: use.bytes
        }
        WaitRows {
            visible: page.disk === null && !use.failed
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
        id: largest
        readonly property var list: page.other ? folders.largest : use.largest
        title: page.other ? "Largest on this disk" : "Largest in your home"
        visible: largest.list.length > 0
        Repeater {
            model: largest.list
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
        visible: page.other && folders.trash !== null
        SettingsRow {
            title: "Trash"
            text: "The trash shows it together with that of the other disks."
            value: folders.trash ? page.held(folders.trash) : ""
            Button { text: "Open"; onClicked: page.files("trash:///") }
        }
    }

    SettingsGroup {
        title: "Make room"
        visible: !page.other
        SettingsRow {
            row: "trash"
            title: "Trash"
            text: page.items > 0 ? "Emptied, it is gone for good. Snapshots may still hold earlier versions." : ""
            value: page.info ? page.held(page.info.trash) : ""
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
        visible: !page.other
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
