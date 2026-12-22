// A change of a screen on trial: kept only when someone can still read this and says so. Left
// alone, or with Escape, what was before comes back.
import QtQuick
import Strix

SettingsQuestion {
    id: root

    /// The screens (SettingsMonitors)
    required property var monitors

    title: "Keep this?"
    text: "If you do nothing, the screen goes back to how it was in " + root.monitors.seconds + (root.monitors.seconds === 1 ? " second." : " seconds.")
    rejectText: "Go back"
    acceptText: "Keep"
    Component.onCompleted: open()
    onAccepted: root.monitors.keep()
    onRejected: root.monitors.takeBack()
}
