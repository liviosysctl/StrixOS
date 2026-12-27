// A page of Settings: its groups (SettingsGroup) one under the other in one column. The window gives
// it its width, says when it is on screen (`active`) and draws its title; the page tells how things
// stand in one line (`status`). It holds its services (Process, FileView and the like) beside its
// groups. The welcome shows SettingsNetwork without a window: `settings` is null there.
import QtQuick
import Strix

Column {
    id: root

    /// The scope of Settings (Settings.qml), null outside its window
    property var settings: null
    property bool active: false
    /// Its title, where it is another than its name in the list
    property string title: ""
    /// How things stand, under the title; empty where the first rows say it
    property string status: ""
    /// Its sign beside the title (StrixMark), where it is another than that of SettingsIndex just now
    property string sign: ""
    /// What the page is about is being done just now, and how far it is: -1 while nobody knows. Its sign
    /// beside the title shows both
    property bool working: false
    property real share: -1
    /// It went wrong the last time
    property bool failed: false
    /// One control at the right of the title
    property Component aside: null

    spacing: Theme.space6

    /// Asks before something that cannot be taken back: { title, text, accept }
    function confirm(question, done) {
        if (root.settings && root.settings.window) root.settings.window.confirm(question, done)
        else done()
    }
    /// Says what was done, with the way back where there is one
    function say(text, undo) { if (root.settings && root.settings.window) root.settings.window.say(text, undo) }
    /// A form or a field that had the keyboard is gone: the window takes it back
    function release() { if (root.settings && root.settings.window) root.settings.window.release() }
    /// A command that needs root, in the terminal of Settings: one at a time, so whatever starts one
    /// waits while it is `busy`
    readonly property bool busy: !!root.settings && root.settings.busy
    function asRoot(script, what) { if (root.settings) root.settings.asRoot(script, what) }
}
