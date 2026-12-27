// The update in the Strix app: whether there is a newer version, what it brings and how big it is,
// the one button, how it goes and how it ended, what runs now and the way back to the version
// before. What it shows comes from Updater; the work is a service of the machine, so this page may
// be closed at any time.
import QtQuick
import QtQuick.Templates as T
import Quickshell
import Strix
import "StrixAppUpdateWords.js" as Words

Item {
    id: root

    property var app
    property bool shown: false
    /// The whole width the window has for it, and what is free at both sides of that
    property real room: width
    property real air: 0
    /// What Page Up and Page Down turn
    readonly property Item scroller: sheet

    readonly property var job: Updater.job.state
    /// How the last run ended, until the next one begins or it was looked for updates again
    readonly property var end: job && !Updater.busy && !(Updater.found && Updater.found.checked > job.ended) ? job.end : null
    readonly property bool well: !!end && end.code === 0
    readonly property var standing: Updater.standing || ({})
    readonly property var restart: standing.restart || []
    /// The store works on the same system: one after the other
    readonly property bool held: StrixAppStoreShelf.job.busy

    onShownChanged: if (shown) root.arrive()
    Component.onCompleted: if (shown) root.arrive()
    function arrive() {
        Updater.stand()
        if (!Updater.found) Updater.look()
        Updater.weigh()
    }
    Connections { target: Updater; enabled: root.shown; function onAvailableChanged() { Updater.weigh() } }

    function when(at) { return Qt.formatDateTime(new Date(at * 1000), "d MMMM, HH:mm") }
    readonly property string how: {
        if (Updater.size) return (Updater.size.download > 0 ? Words.size(Updater.size.download) + " to download. " : "Almost nothing to download. ")
        return Updater.size === null ? "Working out how much there is to download. " : ""
    }

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        reading: "Update"
        caption: root.standing.version ? "Strix " + root.standing.version + (root.standing.made ? " of " + Qt.formatDateTime(new Date(root.standing.made * 1000), "d MMMM") : "") + " runs" : ""
        aside: Row {
            spacing: Theme.space2
            Button {
                anchors.verticalCenter: parent.verticalCenter
                visible: !Updater.busy
                text: "Look for updates"
                // While it looks, the sign beside the words below says so
                enabled: !Updater.checking
                onClicked: Updater.look()
            }
            Button {
                visible: Updater.available && !Updater.job.running
                effect: "fill"
                text: Updater.starting ? "Starting" : root.end && !root.well ? "Try again" : "Update now"
                loading: Updater.starting
                enabled: !root.held
                onClicked: Updater.start()
            }
        }
    }

    Flickable {
        id: sheet
        // Wider than what it holds, so that it does not cut off the ring of a button at its edge
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: -Theme.space4; rightMargin: -Theme.space4; topMargin: Theme.space5 }
        contentHeight: col.implicitHeight + Theme.space4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: ScrollBar { parent: root; x: root.room + root.air - width; y: sheet.y; height: sheet.height }
        Column {
            id: col
            x: Theme.space4
            width: sheet.width - 2 * x
            spacing: Theme.space6

            // -------------------------------------------------------- What is the matter
            Column {
                width: parent.width
                spacing: Theme.space3
                Item {
                    width: parent.width
                    height: Math.max(sign.height, line.height)
                    readonly property bool current: root.current && !Updater.checking
                    // Its line runs while it looks and goes with the update; all of it is whole when there
                    // is nothing to do
                    WorkMark {
                        id: sign
                        anchors.verticalCenter: parent.verticalCenter
                        width: 88
                        height: 88
                        sign: "update"
                        working: Updater.checking || Updater.busy
                        share: Updater.job.running ? Words.course(root.job).share : -1
                        rest: parent.current ? 1 : 0.5
                        bad: !!root.end && !root.well
                    }
                    Label {
                        id: line
                        anchors.verticalCenter: parent.verticalCenter
                        x: sign.width + Theme.space4
                        width: parent.width - x
                        wrapMode: Text.WordWrap
                        textStyle: "title"
                        text: root.headline
                    }
                }
                Label { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: root.below }
                Column {
                    visible: root.restart.length > 0 && !Updater.busy
                    width: parent.width
                    spacing: Theme.space3
                    Repeater {
                        model: root.restart
                        Label { required property string modelData; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: modelData }
                    }
                    PowerAsk { id: power }
                    Button {
                        iconName: "rotate-cw"
                        text: power.asking === "restart" ? "Restart now, open windows close" : "Restart the computer"
                        onClicked: power.pressed("restart")
                    }
                }
                StrixAppUpdateRun { visible: Updater.job.running || !!root.end && !root.well; job: Updater.job }
            }

            // -------------------------------------------------------- What it brings
            StrixAppUpdateChanges { visible: Updater.available && !Updater.job.running; changes: Updater.found }

            // -------------------------------------------------------- What was before
            StrixAppGroup {
                id: before
                readonly property var older: root.standing.before || null
                readonly property var newer: root.standing.newer || null
                visible: (!!older || !!newer) && !Updater.job.running
                title: "Other versions on this computer"
                gap: Theme.space2
                Repeater {
                    model: [before.newer, before.older].filter(v => v)
                    Item {
                        id: version
                        required property var modelData
                        readonly property bool forward: !!before.newer && modelData.number === before.newer.number
                        width: parent.width
                        height: Math.max(Theme.control, words.implicitHeight)
                        Label {
                            id: words
                            anchors { left: parent.left; right: button.left; rightMargin: Theme.space4; verticalCenter: parent.verticalCenter }
                            wrapMode: Text.WordWrap
                            text: "Version " + version.modelData.number + " from " + root.when(version.modelData.at)
                        }
                        Button {
                            id: button
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            enabled: !Updater.busy && !root.held
                            text: version.forward ? "Use the newer one" : "Go back to it"
                            onClicked: Updater.go(version.modelData.number)
                        }
                    }
                }
                Button { x: -leftPadding; variant: "quiet"; text: "All versions"; onClicked: Quickshell.execDetached(["qs", "-c", "strix", "ipc", "call", "settings", "open", "versions", ""]) }
            }

            // -------------------------------------------------------- The last one
            Column {
                visible: !Updater.available && !Updater.job.running && last.groups.length > 0
                width: parent.width
                spacing: Theme.space4
                Label { textStyle: "title"; text: Updater.news && Updater.news.at ? "The update of " + root.when(Updater.news.at) : "The last update" }
                StrixAppUpdateChanges { id: last; changes: Updater.news }
            }
        }
    }

    /// Looked, answered, and there is nothing newer
    readonly property bool current: !Updater.busy && !(root.end && !root.well) && Updater.job.problem === "" && root.restart.length === 0
        && !Updater.available && !Updater.failed && !!Updater.found && !Updater.found.offline
    readonly property string headline: {
        const found = Updater.found
        if (Updater.starting) return Updater.job.asking ? "The password is asked for." : Updater.going > 0 ? "Going to version " + Updater.going + "." : "The update is starting."
        if (Updater.job.running && root.job) return root.job.kind === "back" ? "Going to version " + root.job.subject + "." : "Strix is updating."
        if (root.end && !root.well) return root.end.code === 130 ? "The update was stopped." : root.job.kind === "back" ? "Going back did not work." : root.end.code === 7 ? "The update was undone." : "The update did not work."
        if (Updater.job.problem !== "") return Updater.going > 0 ? "Going to version " + Updater.going + " was not started." : "The update was not started."
        if (root.restart.length > 0) return "Restart to finish the update."
        if (Updater.checking && !Updater.available) return "Looking for a newer version."
        if (Updater.available) {
            const n = (found.added || []).length + (found.changed || []).length + (found.fixed || []).length
            return n > 0 ? "A newer version with " + Words.many(n, "change") + "." : "A newer version is there."
        }
        if (Updater.failed) return "Looking for updates did not work."
        if (!found) return "Nobody has looked for updates yet."
        return found.offline ? "The update server cannot be reached." : "Strix is up to date."
    }
    readonly property string below: {
        const found = Updater.found
        if (Updater.job.asking) return "Nothing changes before you entered it."
        if (Updater.busy) return ""
        if (root.end && !root.well) return root.end.code === 7 ? "The desktop did not start with the new version. The one before it runs again." : root.end.message
        if (Updater.job.problem !== "") return Updater.job.problem
        if (root.held) return "An app is being installed or removed. The update can start after it."
        if (root.restart.length > 0) return ""
        if (Updater.available && found.offline) return "The update server cannot be reached now."
        if (Updater.available) return root.how + "The update takes some minutes, and you can go on working."
        if (Updater.failed) return "The journal of strix-update-check says why."
        if (!found) return ""
        return found.offline ? "Check the network, then look again." + (found.checked > 0 ? " The last answer is from " + root.when(found.checked) + "." : "") : "Last looked " + root.when(found.checked) + "."
    }
}
