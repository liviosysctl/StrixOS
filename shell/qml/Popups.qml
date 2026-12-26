// What drops out of the bar or grows out of the dock: the calendar, the quick panels, the tray,
// the messages and the panels of the dock's tools. Only one of them is open at a time, and this is
// the one place that knows which, so all of them fold back the same way: the way of everything that stands
// in front (Front, WayOut), the key of the hotkeys (Super), and whatever Hyprland does to the
// windows meanwhile (another workspace, a new window, another one in front).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

Singleton {
    id: root

    /// "", "calendar", "update", "wifi", "bluetooth", "phone", "sound", "power", "session", "tray",
    /// "notifications", or a panel of the dock (DockPanel): "media", "night"
    property string current: ""
    /// The screen it is on
    property string screen: ""
    readonly property bool open: root.current !== ""

    /// The windows of the pieces at the left and the right of the screens (Sides). They belong to
    /// whatever is open here, so a press on one does what it is for and is not used up by closing
    property var sides: []

    /// What the session panel asks when it opens: "log-out", "restart" or "shut-down" (SessionPanel)
    property string question: ""
    function ask(what) {
        root.question = what
        root.show("session", root.here())
    }

    function show(name, screen) {
        root.screen = screen
        root.current = name
    }
    function close() { root.current = "" }
    function toggle(name, screen) {
        const again = root.folded === name + "@" + screen && Date.now() - root.foldedAt < 1500
        root.folded = ""
        if (root.shows(name, screen)) root.close()
        else if (!again) root.show(name, screen)
    }
    /// What Super folded back last, and when: the hotkey that follows is the one that opened it, and
    /// it means closing, not opening it again
    property string folded: ""
    property double foldedAt: 0
    /// One of these is asked to go, unless another has taken its place meanwhile
    function leave(names, screen) {
        if (root.screen === screen && names.indexOf(root.current) >= 0) root.close()
    }
    function shows(name, screen) { return root.current === name && root.screen === screen }

    /// The screen that has the focus, for what is opened with a key
    function here() {
        return Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name
            : Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
    }

    /// A key pressed while one is open, in it or in the bar it hangs from. Escape goes the way of
    /// everything (Front). Super is the start of a hotkey: the popup is gone and its focus grab
    /// with it before Hyprland runs the hotkey, which then reaches the windows as if nothing had
    /// been open.
    function key(event) {
        if (event.key === Qt.Key_Escape) {
            if (root.open) Front.back()
            event.accepted = true
        } else if (event.key === Qt.Key_Meta || event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R) {
            if (!root.open) return
            root.folded = root.current + "@" + root.screen
            root.foldedAt = Date.now()
            root.close()
            // The hotkey means the window from before, not the one under the pointer
            Front.handBack()
        }
    }

    // What a hotkey without Super, a gesture or an app does: another workspace, a new window,
    // another window in front. Taking the focus for the popup itself reports no window, which is
    // not a change, and neither is the window under the pointer that has them for a moment before
    // the popup does (WayOut).
    property string window: ""
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activewindowv2") {
                if (event.data === "") return
                if (root.open && Front.top && !Front.top.held) return
                if (root.window !== "" && root.window !== event.data) root.close()
                root.window = event.data
            } else if (["workspace", "activespecial", "openwindow", "fullscreen"].indexOf(event.name) >= 0) {
                root.close()
            }
        }
    }
}
