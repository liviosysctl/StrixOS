// Settings › Versions: the update, and the versions of the system that are still installed. Every
// update and every rebuild leaves the version before it; one press goes back to it
// (strix-generations). "Changes" lists what a version changed against the one before it, package by
// package. Whether an update is ready comes from the check of the session (update.json).
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import "StrixAppUpdateWords.js" as Words

SettingsPage {
    id: page

    /// null until they were read
    property var told: null
    readonly property var list: page.told || []
    /// The older versions show too
    property bool all: false
    /// Going back is mostly one or two steps: the newest five and the one that runs, the rest on demand
    readonly property var few: page.list.filter((v, i) => page.all || i < 5 || v.current)
    property var update: null
    readonly property var current: page.list.find(v => v.current) || null
    readonly property int waiting: page.update && page.update.available ? (page.update.changes || []).length : 0
    readonly property bool ready: !!(page.update && page.update.available)

    working: Updater.busy
    share: Updater.job.running ? Words.course(Updater.job.state).share : -1

    status: page.settings ? page.settings.version + (page.current ? ", from " + page.when(page.current.date) : "") : ""

    /// "2026-11-20 07:02:55" as "20 Nov 2026, 07:02"
    function when(text) {
        const date = new Date(String(text).replace(" ", "T"))
        return isNaN(date.getTime()) ? text : Qt.formatDateTime(date, "d MMM yyyy, HH:mm")
    }

    onActiveChanged: if (active) { page.all = false; read.running = true; check.reload() }
    Connections {
        target: page.settings
        function onRanAsRoot() { read.running = true }
    }
    // Another version runs, or a new one is there
    Connections { target: Updater; enabled: page.active; function onStandingChanged() { read.running = true } }

    Process {
        id: read
        command: ["strix-generations", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.told = JSON.parse(text).sort((a, b) => b.generation - a.generation) } catch (e) { page.told = [] }
            }
        }
    }
    FileView {
        id: check
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/update.json"
        printErrors: false
        onLoaded: { try { page.update = JSON.parse(text()) } catch (e) { page.update = null } }
        onLoadFailed: page.update = null
    }

    /// The version whose changes are listed, and the list (null while it is read)
    property int shown: -1
    property var changes: null
    Process {
        id: readChanges
        stdout: StdioCollector { onStreamFinished: { try { page.changes = page.lines(JSON.parse(text)) } catch (e) { page.changes = [] } } }
    }
    function show(generation) {
        if (page.shown === generation) { page.shown = -1; return }
        page.shown = generation
        page.changes = null
        readChanges.running = false
        readChanges.command = ["strix-generations", "diff", String(generation), "--json"]
        readChanges.running = true
    }
    /// What dix found: { name, change } with "5.3.6 → 5.4.9", "0.5.8, new", "1.59.0, removed"
    function lines(diff) {
        return (diff.diffs || []).filter(d => d.kind === "version").map(d => ({
            name: d.name,
            change: d.versions.map(v => v.kind === "changed" ? v.old.name + " → " + v.new.name
                // Some packages have no version of their own
                : [v.version.name, v.kind === "added" ? "new" : v.kind === "removed" ? "removed" : ""].filter(w => w).join(", ")).join("; ")
        }))
    }

    SettingsGroup {
        SettingsRow {
            row: "update"
            iconName: page.ready ? "download" : page.update ? "circle-check" : "refresh-cw"
            title: page.ready ? "An update is ready" : "Update"
            text: page.ready ? (page.waiting > 0 ? page.waiting + (page.waiting === 1 ? " change" : " changes") : "")
                : page.update ? "No newer version at the last check" : "Fetches the newest version and every theme repository"
            Button {
                text: "Update now"
                effect: page.ready ? "fill" : ""
                loading: Updater.starting
                onClicked: Updater.start()
            }
        }
        SettingsRow {
            row: "news"
            title: "What the last update brought"
            link: true
            onPressed: Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "news", "open"])
        }
    }

    SettingsGroup {
        title: "Installed"
        note: "The boot menu starts each of them too, should the newest not start."
        WaitRows { visible: page.told === null; width: parent.width; text: "Reading the installed versions"; rows: 5; row: Theme.control + Theme.space5 }
        SettingsRow { visible: page.told !== null && page.list.length === 0; title: "No installed version found" }
        Repeater {
            model: page.few
            SettingsRow {
                id: version
                required property var modelData
                required property int index
                readonly property bool open: page.shown === modelData.generation
                row: index === 0 ? "installed" : ""
                title: page.when(modelData.date)
                text: "Generation " + modelData.generation + ", NixOS " + modelData.nixosVersion
                // On one line like the commits of a branch: the full moon is the one that runs
                mark: Phase { width: Theme.space3; ring: Theme.alpha(Theme.light, 0.75); full: version.modelData.current ? 1 : 0 }
                component Line: Rectangle { parent: version; x: Theme.space3 / 2; width: Theme.lineHair; color: Theme.alpha(Theme.light, 0.3) }
                Line { visible: version.index > 0; height: version.middle - Theme.space2 }
                Line { visible: version.index < page.few.length - 1; y: version.middle + Theme.space2; height: version.height - y }
                Button { variant: "quiet"; text: version.open ? "Hide" : "Changes"; onClicked: page.show(version.modelData.generation) }
                Item {
                    width: there.width
                    height: there.height
                    Button {
                        id: there
                        // The one that runs keeps its place, so the buttons stand under each other
                        opacity: version.modelData.current ? 0 : 1
                        text: "Go back"
                        enabled: !version.modelData.current && !page.busy
                        onClicked: {
                            const to = version.modelData.generation
                            page.confirm({
                                title: "Go back to generation " + to + "?",
                                text: "The system of " + page.when(version.modelData.date) + " runs again at once. Your files stay as they are.",
                                accept: "Use generation " + to
                            }, () => Updater.go(to))
                        }
                    }
                    Label { visible: version.modelData.current; anchors.centerIn: parent; textStyle: "caption"; color: Theme.textMuted; text: "Running" }
                }
                below: SettingsDiff { visible: version.open; width: parent ? parent.width : 0; entries: version.open ? page.changes : [] }
            }
        }
        SettingsRow {
            visible: page.few.length < page.list.length
            title: "Show " + (page.list.length - page.few.length) + " more"
            link: true
            unfolds: true
            onPressed: page.all = true
        }
        SettingsRow {
            row: "tidy"
            title: "Tidy up"
            text: "Only the newest five stay to go back to, and the room of the rest is free"
            HoldButton {
                text: "Hold to tidy up"
                done: "See the terminal"
                enabled: finished || page.list.length > 5 && !page.busy
                onHeld: page.asRoot("sudo strix-generations clean", "Removing old versions")
            }
        }
    }
}
