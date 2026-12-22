// Restart and shut down on the lock screen and at the login, where a slip of the hand must not cost
// what is open: both ask once more for a few seconds, as in the session panel (SessionPanel).
// PowerRow shows it; one of these is behind the rows of all screens.
import QtQuick
import Quickshell

Scope {
    id: root

    /// What is asked: "", "restart" or "shut-down"
    property string asking: ""

    function ask(what) {
        root.asking = what
        patience.restart()
    }
    function no() { root.asking = "" }
    function yes() {
        const command = { "restart": "reboot", "shut-down": "poweroff" }[root.asking]
        root.asking = ""
        if (command) Quickshell.execDetached(["systemctl", command])
    }
    /// A click on one of the two: the first asks, the second does it
    function pressed(what) {
        if (root.asking === what) root.yes()
        else root.ask(what)
    }

    Timer { id: patience; interval: 6000; onTriggered: root.no() }
}
