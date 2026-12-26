// The page of one app in the store: what it is, its version, its size, its licence and where it
// comes from, and the buttons that install, open or remove it, with the progress under them.
import QtQuick
import QtQuick.Templates as T
import Quickshell
import Strix
import "StrixAppUpdateWords.js" as Words

Flickable {
    id: root

    required property string attr
    signal leave()
    /// Where the edge of the window is, for its scroll bar
    property real edge: width
    /// The keys go on here
    function land(reason) { way.forceActiveFocus(reason) }

    readonly property var known: StrixAppStoreShelf.known[attr] || ({})
    /// null while it is read or when the nixpkgs of this computer lacks it
    readonly property var facts: known.app || null
    readonly property bool missing: known.app === null
    readonly property var app: StrixAppStoreShelf.hits.find(h => h.attr === attr) || root.kept
    /// The row it was opened from: a search that goes on may find others
    property var kept: ({ attr: attr, name: attr.split(".").pop(), text: "", version: "", state: "" })
    onAppChanged: if (app !== kept) kept = app
    readonly property var entry: app.state !== "" ? StrixAppStoreShelf.entry(app) : null

    readonly property var job: StrixAppStoreShelf.job
    readonly property bool mine: attr !== "" && StrixAppStoreShelf.at === attr
    readonly property bool failed: !!job.state && job.state.subject === attr && !!job.state.end && job.state.end.code !== 0 && !job.busy
    readonly property string held: StrixAppStoreShelf.held !== "" && !mine ? StrixAppStoreShelf.held + " This can start after it." : ""

    contentHeight: col.implicitHeight + Theme.space4
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    T.ScrollBar.vertical: ScrollBar { parent: root.parent; x: root.edge - width; height: root.height }
    Component.onCompleted: StrixAppStoreShelf.about(attr)

    readonly property string size: {
        const s = known.size
        if (!s) return !root.facts || root.facts.works ? "Working it out" : ""
        if (s.there !== undefined) return s.there > 0 ? Words.size(s.there) + " with everything it needs, some of it shared with other apps" : ""
        // It is here in another make than that of the list, as Steam with its parts
        if (root.app.state !== "") return ""
        if (s.unpacked === undefined) return "Unknown"
        return s.download > 0 ? Words.size(s.download) + " to download, " + Words.size(s.unpacked) + " on the disk" : "Nothing to download, everything it needs is here"
    }

    Column {
        id: col
        x: Theme.space4
        y: Theme.space1
        width: root.width - 2 * x
        spacing: Theme.space5

        Button { id: way; x: -leftPadding; variant: "quiet"; iconName: "chevron-left"; text: "Store"; onClicked: root.leave() }

        Item {
            width: parent.width
            height: Math.max(picture.height, words.implicitHeight)
            StrixAppStoreIcon { id: picture; app: root.app; size: 64 }
            Column {
                id: words
                anchors { left: picture.right; leftMargin: Theme.space4; right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Theme.space1
                Label { width: parent.width; elide: Text.ElideRight; textStyle: "title-lg"; text: StrixAppStoreShelf.title(root.app) }
                Label { visible: text !== ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: root.app.text }
            }
        }

        // ------------------------------------------------------------ What one can do
        Column {
            width: parent.width
            spacing: Theme.space3
            Row {
                visible: !root.job.running || !root.mine
                spacing: Theme.space2
                Button {
                    visible: root.app.state === "" && !root.missing
                    effect: "fill"
                    text: root.mine ? "Starting" : root.failed ? "Try again" : "Install"
                    loading: root.mine
                    enabled: root.held === "" && !(root.facts && !root.facts.works)
                    onClicked: StrixAppStoreShelf.install(root.attr)
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!root.entry
                    text: "Open"
                    onClicked: { root.entry.execute() }
                }
                Button { visible: root.app.state === "installed" && root.mine; anchors.verticalCenter: parent.verticalCenter; text: "Starting"; loading: true }
                BinButton {
                    visible: root.app.state === "installed" && !root.mine
                    text: "Remove"
                    Accessible.name: "Remove " + root.app.name
                    enabled: root.held === ""
                    onClicked: StrixAppStoreShelf.remove(root.attr)
                }
            }
            Label {
                visible: text !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                color: root.failed && root.held === "" ? Theme.text : Theme.textMuted
                text: root.job.starting && root.mine ? "The password is asked for."
                    : root.mine ? (root.job.state && root.job.state.kind === "remove" ? "It is being removed." : "It is being installed.") + " Strix builds itself anew for this, which takes some minutes."
                    : root.held !== "" ? root.held
                    : root.failed ? (root.job.state.end.code === 130 ? "It was stopped." : root.job.state.end.message)
                    : root.job.problem !== "" && StrixAppStoreShelf.last === root.attr ? root.job.problem
                    : root.missing ? "The nixpkgs of this computer does not have it yet. It comes with one of the next updates."
                    : root.facts && !root.facts.works ? "Nixpkgs marks it as broken, insecure or not made for this kind of computer, so it cannot be installed."
                    : root.app.state === "system" ? "It comes with Strix and stays." : ""
            }
            StrixAppUpdateRun { visible: root.job.running && root.mine || root.failed; job: root.job }
        }

        // ------------------------------------------------------------ What it is
        StrixAppGroup {
            title: "About"
            gap: Theme.space3
            visible: !root.missing
            Label {
                visible: text !== ""
                width: parent.width
                wrapMode: Text.WordWrap
                // Nixpkgs breaks its lines after 80 letters: paragraphs again
                text: root.facts && root.facts.text ? root.facts.text.trim().replace(/([^\n])\n(?![\n\-*•\s])/g, "$1 ") : ""
            }
            WaitRows { visible: !root.facts && !root.known.problem; width: parent.width; rows: 2; row: Theme.space5; detail: 0; Accessible.name: "Reading what it is" }
            Properties {
                width: parent.width
                model: [
                    { label: "Version", value: root.facts ? root.facts.version : root.app.version },
                    { label: "Size", value: root.size },
                    { label: "Licence", value: !root.facts ? "" : root.facts.unfree ? "Not free software" : Words.few(root.facts.licences, 3) },
                    { label: "In nixpkgs", value: root.attr, mono: true }
                ].filter(p => p.value !== "")
            }
            Label { visible: root.app.state === "" && !!root.known.size && root.known.size.builds > 0; width: parent.width; wrapMode: Text.WordWrap; color: Theme.textMuted; text: "Part of it is built on this computer, which can take longer." }
            Row {
                spacing: Theme.space2
                x: -Theme.space3
                Button { visible: !!root.facts && root.facts.homepage !== ""; variant: "quiet"; iconName: "arrow-up-right"; text: "Homepage"; onClicked: Quickshell.execDetached(["xdg-open", root.facts.homepage]) }
                Button { visible: !!root.facts && root.facts.changelog !== ""; variant: "quiet"; iconName: "arrow-up-right"; text: "What is new in it"; onClicked: Quickshell.execDetached(["xdg-open", root.facts.changelog]) }
            }
            Notice {
                visible: root.known.problem !== undefined
                width: parent.width
                kind: "error"
                word: "Not read"
                text: "Nix could not tell more about it."
                action: "Try again"
                onTriggered: StrixAppStoreShelf.again(root.attr)
            }
        }
    }
}
