// The window Files, a program of its own beside the shell, with the same parts and the same light:
//   qs -p /etc/xdg/quickshell/strix/Files.qml
// Its command strix-files (packages/files) says by the environment what it is opened for:
//   FILES_AT      the folder to begin in, or trash: (the home without it)
//   FILES_SHOW    paths to be chosen in it, one per line
//   FILES_LOOK    1: the first of them is looked at as well, an archive somebody opened
//   FILES_ASK     a file with what another program asks for, written by the service of the portal (packages/files/portal)
//   FILES_HELPER  the program that reads and moves the files (packages/files/helper)
//   FILES_EDITOR  the editor for "Open in Code", FILES_PHONE the link to the phone, FILES_ASSISTANT the window with the
//                 chat; without them that is not offered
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

    // Another program waits for a file: what it wants stands in a file, and what is chosen goes into another one beside it.
    // Who closes the window has cancelled, which ends with 0; where the window itself cannot do it, 1 lets another dialog ask
    readonly property string ask: Quickshell.env("FILES_ASK") ?? ""
    property var request: null
    FileView { path: root.ask; blockLoading: true; onLoaded: { try { root.request = JSON.parse(text()) } catch (e) { Qt.exit(1) } } onLoadFailed: if (root.ask !== "") Qt.exit(1) }
    FileView { id: answer; path: root.request?.answer ?? ""; preload: false; printErrors: false; onSaved: Qt.quit(); onSaveFailed: Qt.exit(1) }

    readonly property var shown: (Quickshell.env("FILES_SHOW") ?? "").split("\n").filter(p => p !== "")

    FloatingWindow {
        title: root.request?.title || "Files"
        implicitWidth: 1280
        implicitHeight: 860
        minimumSize: Qt.size(760, 520)
        color: Theme.background
        // What is being copied goes on without the window: the helper brings it to its end and says so on the desktop
        onVisibleChanged: if (!visible) Qt.quit()
        // Not before it is known what it is for
        Loader {
            anchors.fill: parent
            focus: true
            active: root.ask === "" || root.request !== null
            sourceComponent: FilesWindow {
                looks: Quickshell.env("FILES_LOOK") === "1"
                start: root.request?.folder || Quickshell.env("FILES_AT") || Quickshell.env("HOME")
                request: root.request; shown: root.shown
                onAnswered: what => answer.setText(JSON.stringify(what))
                onGone: Qt.quit()
            }
        }
    }
}
