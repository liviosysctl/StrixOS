// The sounds of the desktop (packages/sounds, a set in the key of each god): locking, unlocking, a
// message, a capture, a mistake. Played by pw-play as notification sounds, so the volume of
// notifications in PipeWire holds them too. Settings › Sound switches them off (Desktop.sounds).
pragma Singleton
import QtQuick
import Quickshell
import Strix

Singleton {
    id: root

    readonly property string dir: Quickshell.env("STRIX_SOUNDS") || ""
    /// pw-play does not start again for a sound that is already playing
    property var playing: ({})

    /// lock, unlock, notify, capture or error
    function play(name) {
        if (!Desktop.sounds || root.dir === "") return
        const god = Theme.order.indexOf(Theme.current) >= 0 ? Theme.current : "saturnus"
        if (root.playing[name] && Date.now() - root.playing[name] < 250) return
        root.playing[name] = Date.now()
        Quickshell.execDetached(["pw-play", "--media-role=Notification", "--volume=0.7",
            root.dir + "/" + god + "/" + name + ".wav"])
    }
}
