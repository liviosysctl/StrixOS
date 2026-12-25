// What an update brought (strix-update writes /var/lib/strix/news.json): a sheet over the dimmed
// desktop the first time the shell sees a new one, in the groups of the changelog, with the summary
// of the release when the version is new (/etc/strix/changelog.md). Search "What changed" (ipc news
// open) brings it back. Esc, a click beside it or "Close" closes it. What was seen is kept in
// ~/.local/state/strix/news-seen.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix

Scope {
    id: root

    property bool open: false
    property var news: null
    property string seen: ""
    property bool seenRead: false
    /// The summary of the release, when this update brought a new version
    property string summary: ""
    /// At most this many lines in a group; the rest is counted
    readonly property int most: 6

    readonly property var groups: root.news ? [
        { title: "New", lines: root.news.added || [] },
        { title: "Changed", lines: root.news.changed || [] },
        { title: "Fixed", lines: root.news.fixed || [] }
    ].filter(g => g.lines.length > 0) : []

    function show() {
        if (root.groups.length > 0) root.open = true
        else Pill.say("file", "Nothing to tell about the last update")
    }
    function close() {
        root.open = false
        if (root.news && root.seen !== root.news.to) {
            root.seen = root.news.to
            Quickshell.execDetached(["mkdir", "-p", Quickshell.env("HOME") + "/.local/state/strix"])
            seenFile.setText(root.news.to + "\n")
        }
    }
    /// A new one that was not seen comes up by itself, a moment after the desktop is there
    function check() {
        if (root.seenRead && root.news && root.news.to !== root.seen && root.groups.length > 0) arrive.restart()
    }

    // By itself it comes once an update is through, and sounds like something that is done
    Timer { id: arrive; interval: 2500; onTriggered: { Sounds.play("done"); root.show() } }

    IpcHandler {
        target: "news"
        // Not "show": qs takes that word of a call for a command of its own and prints its help
        function open(): void { root.show() }
        function isOpen(): bool { return root.open }
    }

    FileView {
        id: seenFile
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/news-seen"
        printErrors: false
        onLoaded: { root.seen = text().trim(); root.seenRead = true; root.check() }
        onLoadFailed: { root.seenRead = true; root.check() }
    }

    FileView {
        path: "/var/lib/strix/news.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { root.news = JSON.parse(text()) } catch (e) { root.news = null }
            changelog.reload()
            root.check()
        }
    }

    // The summary is the first paragraph under the heading of the version
    FileView {
        id: changelog
        path: "/etc/strix/changelog.md"
        printErrors: false
        onLoaded: {
            root.summary = ""
            if (!root.news || !root.news.version) return
            const lines = text().split("\n")
            const at = lines.findIndex(l => l.startsWith("## v" + root.news.version + " "))
            if (at < 0) return
            const rest = lines.slice(at + 1).join("\n").trim()
            root.summary = rest.startsWith("#") ? "" : rest.split("\n\n")[0].trim()
        }
    }

    Presence { id: presence; open: root.open }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-news"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

        MouseArea { anchors.fill: parent; onClicked: root.close() }

        Surface {
            id: sheet
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) sheet.engraveFrom(0.5, 0) }
            }
            elevation: "panel"
            opacity: presence.shown
            scale: 0.97 + 0.03 * presence.shown
            transformOrigin: Item.Top
            transform: Translate { y: -Theme.space2 * (1 - presence.shown) }
            width: Math.min(parent.width - Theme.space8 * 2, 560)
            height: Math.min(body.implicitHeight + 2 * Theme.space5, parent.height - Theme.space8 * 2)
            anchors.centerIn: parent

            MouseArea { anchors.fill: parent }

            Flickable {
                anchors { fill: parent; margins: Theme.space5 }
                contentHeight: body.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: body
                    width: parent.width
                    spacing: Theme.space4

                    Column {
                        width: parent.width
                        Label {
                            textStyle: "title"
                            color: Theme.text
                            text: root.summary !== "" ? "Strix " + root.news.version : "New in Strix"
                        }
                        Label {
                            width: parent.width
                            visible: root.summary !== ""
                            wrapMode: Text.WordWrap
                            textStyle: "aside"
                            color: Theme.text
                            text: root.summary
                        }
                    }

                    Repeater {
                        model: root.groups
                        Column {
                            id: group
                            required property var modelData
                            required property int index
                            width: body.width
                            spacing: Theme.space1
                            Label { textStyle: "heading"; color: Theme.text; text: group.modelData.title }
                            Repeater {
                                model: group.modelData.lines.slice(0, root.most)
                                Row {
                                    id: line
                                    required property string modelData
                                    required property int index
                                    width: group.width
                                    spacing: Theme.space2
                                    // Each line arrives a little after the one above it
                                    opacity: 0
                                    Component.onCompleted: appear.start()
                                    SequentialAnimation {
                                        id: appear
                                        PauseAnimation { duration: (group.index * root.most + line.index + 4) * Theme.stagger }
                                        NumberAnimation {
                                            target: line
                                            property: "opacity"
                                            to: 1
                                            duration: Theme.durBase
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Theme.easeOut
                                        }
                                    }
                                    Rectangle {
                                        width: Theme.space1
                                        height: Theme.space1
                                        radius: width / 2
                                        color: Theme.textFaint
                                        // Beside the first line, also where the words need two
                                        y: Theme.space2 - 1
                                    }
                                    Label {
                                        width: line.width - Theme.space3
                                        wrapMode: Text.WordWrap
                                        textStyle: "body"
                                        color: Theme.textMuted
                                        text: line.modelData
                                    }
                                }
                            }
                            Label {
                                visible: group.modelData.lines.length > root.most
                                textStyle: "caption"
                                color: Theme.textFaint
                                text: "and " + (group.modelData.lines.length - root.most) + " more"
                            }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        spacing: Theme.space2
                        Button {
                            variant: "quiet"
                            text: "Every change"
                            onClicked: {
                                root.close()
                                Quickshell.execDetached(["xdg-open", "https://github.com/liviosysctl/StrixOS/blob/main/CHANGELOG.md"])
                            }
                        }
                        Button { id: got; variant: "primary"; text: "Close"; onClicked: root.close() }
                    }
                }
            }
        }

        WayOut {
            name: "news"
            names: root.groups.length > 0 ? ["news"] : []
            open: root.open
            windows: [overlay]
            first: got
            onAsked: root.show()
            onDismissed: root.close()
        }
    }
}
