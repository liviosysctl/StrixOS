// The shell of Strix (12-desktop): wallpaper with the clock and the widgets, a piece in the middle of
// each side of the screen (the bar, the dock, the ways to all windows and to the messages), lock
// screen, search, cheat sheet, the overview of the workspaces, notifications, the OSD, the battery
// warning, the sound of what connects and what leaves, the clipboard history, the theme picker,
// Settings, the password window of polkit, the welcome at the first login, the Strix app
// (StrixApp), what an update brought, what the system did on its own (a start that went back, a
// backup that failed) and the frame times, built from the QML module of StrixUI (import Strix).
// The colors are the session's theme (strix-theme session); the plate on the desktop changes every
// 10 minutes within its album. Widgets stand on a grid on the wallpaper of every screen (DeskWidgets).
//
// Installed as /etc/xdg/quickshell/strix and started by the user service strix-shell:
//   qs -c strix
// Hyprland and scripts reach it with `qs -c strix ipc call <target> <function>`; the targets are
// the IpcHandlers in these files (qs -c strix ipc show lists them).
import QtQuick
import Quickshell
import Strix
import Strix.Shell

ShellRoot {
    id: root

    ThemeFile {
        id: themeFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/theme/tokens.json"
    }

    // Covered by the lock screen or the theme picker, the wallpaper changes without its reveal
    Background { quiet: lock.active || picker.present }
    Bar { id: bar; messages: notifications }
    Dock { bar: bar }
    Lock { id: lock; themeFile: themeFile }
    // Nothing stays open behind the lock screen
    Connections {
        target: lock
        function onActiveChanged() { if (lock.active) Popups.close() }
    }
    // Less motion (Settings › Display): every window of the shell has its times from the Theme
    Binding { target: Theme; property: "reducedMotion"; value: !Desktop.motion }
    Binding { target: PhoneLink; property: "locked"; value: lock.active }
    Binding { target: Sounds; property: "locked"; value: lock.active }
    SearchPanel {}
    StrixApp {}
    Cheatsheet {}
    Notifications { id: notifications }
    VolumeOsd {}
    BatteryWatch {}
    ConnectionWatch {}
    Clipboard {}
    Capture {}
    Switcher {}
    Overview { id: overview }
    Sides { overview: overview; messages: notifications }
    ThemePicker { id: picker }
    Settings { picker: picker }
    Authenticate {}
    Welcome { picker: picker }
    News {}
    SystemWatch {}
    FrameTimes {}
}
