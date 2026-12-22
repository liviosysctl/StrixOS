// The sounds of the desktop (packages/sounds, a set in the key of each god): calm, short and quiet.
// What sounds, and who says so:
//   lock, unlock          the lock screen comes and goes (Lock)
//   error                 a wrong password, there and in the password window (Lock, Authenticate)
//   notify                a message (Notifs); urgent a critical one, capture one of Capture, timer
//                         the timer of the desktop when it is over
//   record, recorded      a recording of the screen starts and stops (Notifs, from Capture)
//   done                  a to-do ticked off (StrixApp, Assistant), a file that reached the phone
//                         (PhoneLink)
//   answer                GLaDOS has answered in the sidebar (Assistant)
//   add, remove           something the owner made or took away: a to-do, an event, a note, an
//                         entry of the clipboard, a file of the inbox; undoing it adds it again
//   copy                  something went to the clipboard from the shell (Clipboard, SearchPanel)
//   theme                 the owner chose another plate or theme (ThemePicker), not its own turn
//                         every ten minutes
//   connect, disconnect   the charger, a Bluetooth device that carries sound, the network
//                         (ConnectionWatch)
//   volume                a step of the volume (VolumeOsd)
//   on, off               a switch (`switched`: Settings, the quick panels, the welcome)
//   open, close           what stands in front of the windows opens and closes (Front, WayOut)
// The stage of Aperture plays its own sounds through here too (Aperture), and so do the motors of
// its figures (`motors`: what is heard when a core blinks or GLaDOS turns). Those have no key and
// several takes each, of which one is picked at random: what moves all the time must not sound
// the same twice. So do the sounds heard often of the desk and the stage (`takes`).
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
    /// second; the small ones are over at once and may come faster, the tick of a tile dragged
    /// over the grid of the sheet fastest of all
    readonly property var gaps: ({ notify: 1000, urgent: 1000, volume: 180, on: 120, off: 120, open: 150, close: 150, tick: 45, "menu-focus": 45, hatch: 120 })
    /// The small ones, heard often: one gives way to another sound that started in the 150 ms
    /// before it, so a panel that folds back as the screen locks says nothing
    readonly property var small: ["volume", "on", "off", "open", "close"]
    /// What the desk does: silent behind the lock screen, where waking up brings the network and
    /// the devices back by itself
    readonly property var desk: ["on", "off", "open", "close", "done", "connect", "disconnect",
        "answer", "add", "remove", "copy", "record", "recorded", "theme"]

    /// The motors of Aperture's figures, and how many takes there are of each (packages/sounds,
    /// motion.rs); the wings of a turret only the game has, without it they are the middling servo
    readonly property var motors: ({ "blink": 4, "servo-s": 5, "servo-m": 4, "servo-l": 3, "nod": 4, "shimmy": 3, "twitch": 4, "spin": 3,
        "arm-s": 4, "arm-m": 4, "arm-l": 4, "shutter": 4, "click": 3, "wings-open": 1, "wings-shut": 1 })
    /// The sounds of the desk and the stage that come in takes, and how many (packages/sounds,
    /// main.rs): the first is name.wav, the others name-2.wav and so on
    readonly property var takes: ({ "tick": 5, "type": 3, "place": 3, "hatch": 3, "volume": 3, "on": 3, "off": 3, "open": 3, "close": 3 })
    /// The menus of the game (the panel of a machine in Aperture, ApPanel) have sounds only there;
    /// without it one of ours stands in
    readonly property var standIns: ({ "menu-focus": "tick", "menu-accept": "on", "menu-back": "off", "menu-invalid": "error" })
    /// The volume every sound is played at
    readonly property real volume: 0.7

    /// The game's own sounds on this machine, if they were cut (sounds.sh), and how many takes of
    /// each event are there: { "arm-l": 4, "lower": 1, … }. Motors are named name-1.wav…, the
    /// others name.wav, name-2.wav…, as ours are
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
    function file(name, motor) {
        const theirs = root.gameTakes[name] || 0
        const count = theirs || (motor ? root.motors[name] : root.takes[name] || 1)
        const take = 1 + Math.floor(Math.random() * count)
        const god = Theme.order.indexOf(Theme.current) >= 0 ? Theme.current : "saturnus"
        const folder = theirs ? root.game : motor ? root.dir + "/motors" : root.dir + "/" + god
        return folder + "/" + name + (motor ? "-" + take : take > 1 ? "-" + take : "") + ".wav"
    }

    /// Plays a sound by its name and says whether it did. `level` is how loud a motor is, 1 as loud
    /// as it was made
    function play(name, level) {
        if (!Desktop.sounds || root.dir === "") return false
        if (root.standIns[name] !== undefined && !root.gameTakes[name]) name = root.standIns[name]
        if (name.startsWith("wings-") && !root.gameTakes[name]) name = "servo-m"
        if (root.motors[name]) {
            // A figure spaces its own motors; they are no sound of the desk and none gives way to them
            if (root.locked) return false
            Quickshell.execDetached(["pw-play", "--media-role=Notification", "--volume=" + (root.volume * Math.max(0, Math.min(1.5, level === undefined ? 1 : level))).toFixed(3),
                root.file(name, true)])
            return true
        }
        if (root.locked && root.desk.indexOf(name) >= 0) return false
        const now = Date.now()
        if (root.playing[name] && now - root.playing[name] < (root.gaps[name] || 250)) return false
        if (root.small.indexOf(name) >= 0 && root.last !== name && now - (root.playing[root.last] || 0) < 150) return false
        root.playing[name] = now
        root.last = name
        Quickshell.execDetached(["pw-play", "--media-role=Notification", "--volume=" + root.volume.toFixed(3),
            root.file(name, false)])
        return true
    }

    /// A switch was flicked on or off
    function switched(on) { root.play(on ? "on" : "off") }
}
