// What fills a disk other than that of the system, for Settings › Storage: its largest folders and the
// trash it has of its own (strix-storage folders). Measuring reads the whole disk, so it runs at the
// lowest priority, only while the disk is on screen, and not again within ten minutes.
import QtQuick
import Quickshell.Io

Item {
    id: root

    property bool active: false
    /// Where the disk is mounted, "" for none
    property string path: ""
    /// What was measured, by path: { at, folders, bytes, trash }
    property var known: ({})
    /// Stopped half way: what it said until then does not count
    property bool cut: false

    readonly property var info: root.known[root.path] || null
    readonly property bool measuring: walk.running
    /// The largest folders, none inside another: [{ path, name, bytes }]
    readonly property var largest: root.info ? root.info.folders : []
    /// { bytes, items }, null where the disk has none
    readonly property var trash: root.info ? root.info.trash : null
    /// All that was counted
    readonly property real bytes: root.info ? root.info.bytes : 0

    /// Forgets the disks that are gone: another one may come to the same place
    function keep(paths) {
        const left = {}
        for (const p of paths) if (root.known[p]) left[p] = root.known[p]
        root.known = left
    }

    visible: false
    onActiveChanged: look()
    onPathChanged: look()
    Component.onCompleted: look()
    function look() {
        if (walk.running) {
            // Another disk was chosen, or nobody looks any more
            if (!root.active || walk.path !== root.path) { root.cut = true; walk.running = false }
            return
        }
        // Not `info`: as the path changes it may still be that of the disk before
        const had = root.known[root.path]
        if (!root.active || root.path === "" || had && Date.now() - had.at < 600000) return
        walk.path = root.path
        walk.running = true
    }

    Process {
        id: walk
        property string path: ""
        command: ["nice", "-n", "19", "strix-storage", "folders", walk.path]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.cut) return
                // One that went away or cannot be read says nothing: it has no folders to show
                let found = { folders: [], bytes: 0, trash: null }
                try { found = JSON.parse(text) } catch (e) { }
                root.known = Object.assign({}, root.known, { [walk.path]: Object.assign(found, { at: Date.now() }) })
            }
        }
        // The next one, chosen while the old one was still ending
        onRunningChanged: if (!running) { root.cut = false; root.look() }
    }
}
