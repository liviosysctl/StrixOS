// A newer version in a quick panel: what changed since the one installed (the first lines of the
// commits, newest first) and the way to install it. The bar shows its mark only while
// strix-update-check has found one.
import QtQuick
import Strix

QuickPanel {
    id: root

    /// update.json of strix-update-check: available, rev, changes
    property var update: null
    readonly property var changes: (root.update && root.update.changes) || []

    /// The update was started: the panel closes
    signal done()

    reading: root.changes.length > 0 ? String(root.changes.length) : "New"
    unit: root.changes.length === 1 ? "change" : root.changes.length > 1 ? "changes" : ""
    caption: "A newer version is ready"
    implicitWidth: 340
    aside: StrixMark { width: 60; height: 60; ink: Theme.text; sign: "update"; arrive: true }

    Repeater {
        model: root.changes.slice(0, 8)
        Label {
            required property string modelData
            x: Theme.space2
            width: parent.width - 2 * Theme.space2
            height: Theme.space5
            verticalAlignment: Text.AlignVCenter
            textStyle: "caption"
            color: Theme.textMuted
            elide: Text.ElideRight
            text: modelData
        }
    }
    QuickHint {
        visible: root.changes.length > 8
        text: "and " + (root.changes.length - 8) + " more"
    }
    ListRow {
        width: parent.width
        iconName: "download"
        text: "Update now"
        onClicked: {
            root.done()
            // The password in the shell's own window, then the page of the update in the Strix app
            Updater.start()
        }
    }
}
