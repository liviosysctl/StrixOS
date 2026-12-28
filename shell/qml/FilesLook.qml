// A look at a file without opening it: the picture, the text, or what is known about it, and the versions of it that the
// snapshots of this PC still have. Left and Right go to the next file, Space and Escape close it.
pragma ComponentBehavior: Bound

import QtQuick
import Strix
import "FilesWords.js" as Words

SideSheet {
    id: root

    required property var store
    property var of: null
    property string words: ""
    property bool whole: true
    property var versions: []
    signal stepped(int by)
    signal brought(var version)
    signal opens()
    signal asked(string what)
    property var facts: null
    /// The first page of a document, a moment of a video, the cover of a song
    property string small: ""
    /// What is in an archive
    property var held: null

    function show(e) {
        of = e; words = ""; versions = []; facts = null; held = null; small = ""; older.open = false
        top()
        const at = e.path
        store.ask({ do: "facts", path: at }, got => { if (of?.path === at) facts = got }, () => {})
        if (!e.folder) {
            if (["pdf", "video", "audio"].includes(e.kind) && !e.kept) store.ask({ do: "thumb", path: at, kind: e.kind }, got => { if (of?.path === at && got) small = Words.url(got) }, () => {})
            if (e.kind === "archive") store.ask({ do: "inside", path: at }, got => { if (of?.path === at) held = got }, () => {})
            if (["text", "code", "other"].includes(e.kind) && e.size > 0) store.ask({ do: "read", path: at }, got => { if (of?.path === at && got) { words = got.text; whole = got.whole } })
            store.ask({ do: "versions", path: at }, got => { if (of?.path === at) versions = got })
        }
        if (!opened) open()
    }

    title: of?.name ?? ""
    caption: of ? Words.names[of.kind] + (of.size !== null && of.size !== undefined ? ", " + Words.size(of.size) : of.holds !== null ? ", " + Words.things(of.holds) : "") + ", " + Words.when(of.time) : ""
    wide: 760
    readonly property bool packed: of?.kind === "archive"
    tools: [
        Button { visible: root.packed && !root.of?.kept; text: "Unpack here"; iconName: "package"; focusPolicy: Qt.NoFocus; onClicked: root.asked("unpack") },
        Button { visible: !root.packed && !root.of?.kept; text: "Open"; iconName: "arrow-up-right"; focusPolicy: Qt.NoFocus; onClicked: root.opens() }
    ]

    Item {
        width: parent.width
        height: 0
        Shortcut { enabled: root.opened; sequences: ["Space"]; onActivated: root.close() }
        Shortcut { enabled: root.opened; sequences: ["Right"]; onActivated: root.stepped(1) }
        Shortcut { enabled: root.opened; sequences: ["Left"]; onActivated: root.stepped(-1) }
        Shortcut { enabled: root.opened; sequences: ["Return"]; onActivated: if (root.packed) root.asked("unpack"); else root.opens() }
    }

    // Before the thing itself: under a long text nobody would find them
    ListRow {
        id: older
        property bool open: false
        visible: root.versions.length > 0
        width: parent.width
        iconName: "history"
        text: root.versions.length === 1 ? "One earlier version" : root.versions.length + " earlier versions"
        ending: open ? "chevron-up" : "chevron-down"
        focusPolicy: Qt.NoFocus
        onClicked: open = !open
    }
    Column {
        visible: older.visible && older.open
        width: parent.width
        Repeater {
            model: root.versions.slice(0, 20)
            ListRow {
                required property var modelData
                width: parent.width
                leftPadding: Theme.space6
                text: Words.when(modelData.time)
                detail: hovered ? "Put it beside this one" : Words.size(modelData.size)
                focusPolicy: Qt.NoFocus
                onClicked: root.brought(modelData)
            }
        }
    }

    Image {
        id: picture
        visible: (root.of?.kind === "image" || root.small !== "") && status !== Image.Error
        width: parent.width
        height: visible && implicitWidth > 0 ? Math.min(root.height - 130, width * implicitHeight / implicitWidth) : 0
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        autoTransform: true
        sourceSize.width: 1500
        source: root.of?.kind === "image" ? Words.url(root.of.path) + "?" + root.of.time : root.small
    }
    Item {
        visible: !picture.visible && root.words === "" && !!root.of && !(root.held?.names.length > 0)
        width: parent.width
        height: visible ? 300 : 0
        FilesFace { anchors.horizontalCenter: parent.horizontalCenter; width: 400; height: 290; of: root.of ?? ({ kind: "other", path: "", name: "", size: 0 }); store: root.store }
    }
    Rectangle {
        visible: root.words !== ""
        width: parent.width
        height: visible ? text.height + 2 * Theme.space4 : 0
        radius: Theme.radiusMd
        color: Theme.surfaceSunken
        // look: font because code is seen in the letters of the terminal
        Label { id: text; x: Theme.space4; y: Theme.space4; width: parent.width - 2 * x; text: root.words.replace(/\t/g, "    ") + (root.whole ? "" : "\n…"); textStyle: "code"; font.family: "JetBrainsMono Nerd Font"; wrapMode: Text.Wrap }
    }
    Column {
        visible: root.held?.names.length > 0
        width: parent.width
        Repeater {
            model: root.held?.names ?? []
            ListRow { required property string modelData; readonly property bool folder: modelData.endsWith("/"); width: parent.width; height: 34; text: modelData.replace(/\/$/, ""); iconName: folder ? "folder" : "file"; focusPolicy: Qt.NoFocus; hoverEnabled: false }
        }
        Label { visible: root.held?.whole === false; x: Theme.space2; text: "And more."; color: Theme.textMuted }
    }
    Properties {
        visible: root.facts !== null
        width: parent.width
        model: root.facts && root.of ? [
            { label: root.of.from ? "Lay in" : "Lies in", value: Words.short(Words.folderOf(root.of.from || root.of.path), root.store.home) },
            { label: "Changed", value: new Date(root.of.time * 1000).toLocaleString(Qt.locale("en_GB"), "d MMMM yyyy, HH:mm") }
        ].concat(root.facts.made ? [{ label: "Made", value: new Date(root.facts.made * 1000).toLocaleString(Qt.locale("en_GB"), "d MMMM yyyy, HH:mm") }] : [], root.facts.link ? [{ label: "Points to", value: root.facts.link }] : [], [{ label: "Belongs to", value: root.facts.owner + ", " + root.facts.rights }]) : []
    }
}
