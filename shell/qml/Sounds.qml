// The sounds of the desktop (packages/sounds, a set in the key of each album): calm, short and quiet.
// What sounds, and who says so:
//   lock, unlock          the lock screen comes and goes (Lock)
//   error                 a wrong password, there and in the password window (Lock, Authenticate)
//   notify                a message (Notifs); urgent a critical one, capture one of Capture, timer
//                         the timer of the desktop when it is over
//   record, recorded      a recording of the screen starts and stops (Notifs, from Capture)
//   done                  what an update brought comes up (News), a file that reached the phone
//                         (PhoneLink)
//   add, remove           something the owner made or took away: a widget, an entry of the
//                         clipboard, a file of the inbox; undoing it adds it again
//   copy                  something went to the clipboard from the shell (Clipboard, SearchPanel)
//   theme                 the owner chose another plate or theme (ThemePicker), not its own turn
//                         every ten minutes
//   connect, disconnect   the charger, a Bluetooth device that carries sound, the network
//                         (ConnectionWatch)
//   volume                a step of the volume (VolumeOsd)
//   on, off               a switch (`switched`: Settings, the quick panels, the welcome)
//   open, close           what stands in front of the windows opens and closes (Front, WayOut)
// Those heard often come in several takes, of which one is picked at random (`takes`).
// Every sound is made at its own loudness on one scale (packages/sounds), so all of them are
// played at the same volume.
// Where the owner has cut the game's own sounds onto this machine (ApertureAssets, sounds.sh:
// Portal 2 from his own Steam library, never shipped), those of an event play in place of ours,
// in as many takes as are there; every other event keeps ours.
// Played by pw-play as notification sounds, so the volume of notifications in PipeWire holds them
// too. Settings › Sound switches them off (Desktop.sounds).
// Calm also means few: a sound does not start again while it still plays, the small ones give way
// to whatever sounded just before them, and behind the lock screen the desk says nothing.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

Singleton {
    id: root

    readonly property string dir: Quickshell.env("STRIX_SOUNDS") || ""
    /// When each sound last started, in ms
    property var playing: ({})
    /// The sound that started last
    property string last: ""
    /// The lock screen is up (set by shell.qml)
    property bool locked: false

    /// The least time between two starts of the same sound, in ms (250 for all the others): pw-play
    /// does not start again for a sound that still plays. Messages that come in a row sound once a
    /// second; the small ones are over at once and may come faster
    readonly property var gaps: ({ notify: 1000, urgent: 1000, volume: 180, on: 120, off: 120, open: 150, close: 150 })
    /// The small ones, heard often: one gives way to another sound that started in the 150 ms
    /// before it, so a panel that folds back as the screen locks says nothing
    readonly property var small: ["volume", "on", "off", "open", "close"]
    /// What the desk does: silent behind the lock screen, where waking up brings the network and
    /// the devices back by itself
    readonly property var desk: ["on", "off", "open", "close", "done", "connect", "disconnect",
        "add", "remove", "copy", "record", "recorded", "theme"]

    /// The sounds that come in takes, and how many (packages/sounds, main.rs): the first is
    /// name.wav, the others name-2.wav and so on
    readonly property var takes: ({ "volume": 3, "on": 3, "off": 3, "open": 3, "close": 3 })
    /// The volume every sound is played at
    readonly property real volume: 0.7

    /// The game's own sounds on this machine, if they were cut (sounds.sh), and how many takes of
    /// each event are there: { "copy": 2, "lock": 1, … }, named name.wav, name-2.wav… as ours are
    readonly property string game: Quickshell.env("STRIX_GAME_SOUNDS")
        || (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/strix/sounds"
    property var gameTakes: ({})
    FileView {
        path: root.game + "/takes.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.gameTakes = JSON.parse(text()) } catch (e) { root.gameTakes = {} } }
        onLoadFailed: root.gameTakes = {}
    }

    /// One take of a sound, at random: from the game where it has the event, else ours
    function file(name) {
        const theirs = root.gameTakes[name] || 0
        const count = theirs || root.takes[name] || 1
        const take = 1 + Math.floor(Math.random() * count)
        const album = Theme.ownAlbums[Theme.current] ? Theme.current : Theme.ownAlbumOrder[0]
        const folder = theirs ? root.game : root.dir + "/" + album
        return folder + "/" + name + (take > 1 ? "-" + take : "") + ".wav"
    }

    /// Plays a sound by its name and says whether it did
    function play(name) {
        if (!Desktop.sounds || root.dir === "") return false
        if (root.locked && root.desk.indexOf(name) >= 0) return false
        const now = Date.now()
        if (root.playing[name] && now - root.playing[name] < (root.gaps[name] || 250)) return false
        if (root.small.indexOf(name) >= 0 && root.last !== name && now - (root.playing[root.last] || 0) < 150) return false
        root.playing[name] = now
        root.last = name
        Quickshell.execDetached(["pw-play", "--media-role=Notification", "--volume=" + root.volume.toFixed(3),
            root.file(name)])
        return true
    }

    /// A switch was flicked on or off
    function switched(on) { root.play(on ? "on" : "off") }
}
