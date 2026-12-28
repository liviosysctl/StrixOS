// The window Files, to be tried: real folders of this PC, through the helper in ../helper. Opened by strix-files.
// FILES_AT=/some/folder opens another folder than the home, FILES_SHOW chooses paths in it, FILES_ASK is what another
// program asks for (../portal); GIT_AT=2026-12-26T13:00 shows it at another hour.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import Strix.Shell

ShellRoot {
    id: root
    settings.watchFiles: false

    /// Less motion, as set on the desktop (Settings, Display)
    property bool calm: false
    Binding { target: Theme; property: "reducedMotion"; value: root.calm }

    ThemeFile { path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/theme/tokens.json"; blockLoading: true }
    FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/desktop.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.calm = JSON.parse(text()).motion === false } catch (e) {} }
    }

    // Another program waits for a file: what it wants stands in a file, and what is chosen goes into another one beside it
    readonly property string ask: Quickshell.env("FILES_ASK") ?? ""
    property var request: null
    FileView { path: root.ask; blockLoading: true; onLoaded: root.request = JSON.parse(text()); onLoadFailed: if (root.ask !== "") Qt.quit() }
    FileView { id: answer; path: root.request?.answer ?? ""; preload: false; printErrors: false; onSaved: Qt.quit(); onSaveFailed: Qt.quit() }

    readonly property var shown: (Quickshell.env("FILES_SHOW") ?? "").split("\n").filter(p => p !== "")

    FloatingWindow {
        title: root.request?.title || "Files"
        implicitWidth: 1280
        implicitHeight: 860
        minimumSize: Qt.size(760, 520)
        color: Theme.background
        onVisibleChanged: if (!visible) Qt.quit()
        // Not before it is known what it is for
        Loader {
            anchors.fill: parent
            focus: true
            active: root.ask === "" || root.request !== null
            sourceComponent: FilesWindow {
                start: root.request?.folder || Quickshell.env("FILES_AT") || Quickshell.env("HOME")
                request: root.request; shown: root.shown
                onAnswered: what => answer.setText(JSON.stringify(what))
                onGone: Qt.quit()
            }
        }
    }
}
