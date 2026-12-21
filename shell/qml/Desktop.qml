// What the desktop does besides showing the god, as set in Settings, kept in
// ~/.config/strix/desktop.json and watched, so an undo in Settings › History comes back at once:
//   clock    date and time on the picture, with what is playing under it (Background; Themes)
//   sounds   the sounds of the desktop (Sounds; Sound)
//   restore  the apps of the last session open again after logging in (strix-session; Power)
//   voice    what Aperture announces is read aloud, where the machine has the voice (ApVoice; Sound)
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool clock: true
    property bool sounds: true
    property bool restore: true
    property bool voice: true

    function set(key, on) {
        root[key] = on
        store.setText(JSON.stringify({ clock: root.clock, sounds: root.sounds, restore: root.restore, voice: root.voice }, null, 2) + "\n")
    }

    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/desktop.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let read = {}
            try { read = JSON.parse(text()) } catch (e) {}
            root.clock = read.clock !== false
            root.sounds = read.sounds !== false
            root.restore = read.restore !== false
            root.voice = read.voice !== false
        }
    }
}
