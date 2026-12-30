// The shell of Strix (12-desktop): wallpaper with the clock, the widgets and the frame, top bar, dock,
// lock screen, search, cheat sheet, the overview of the workspaces, notifications, the OSD, the battery
// warning, the sound of what connects and what leaves, the clipboard history, the theme picker,
// Settings, the password window of polkit, the last minute before the desktop turns off in the
// evening, the welcome at the first login, what an update brought, the end of a job of the machine (an
// update, an app that was installed), what the system did on its own (a start that went back, a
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
    Background { quiet: lock.active || picker.present; barred: bar.shown }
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
    Binding { target: Butler; property: "locked"; value: lock.active }
    SearchPanel {}
    Cheatsheet {}
    Notifications { id: notifications }
    VolumeOsd {}
    BatteryWatch {}
    ConnectionWatch {}
    Clipboard {}
    Capture {}
    Switcher {}
    Overview {}
    ThemePicker { id: picker }
    Settings { picker: picker }
    Authenticate {}
    Evening {}
    Welcome { picker: picker }
    News {}
    SystemWatch {}
    JobWatch {}
    FrameTimes {}
}
