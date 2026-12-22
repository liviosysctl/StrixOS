// The voices of Aperture: reads a line aloud through the program in STRIX_SAY (packages/say: a
// voice for each of the staff, made on this machine, nothing leaves it). The program makes the
// line while the gong rings, says `speaking SECONDS` when it begins, and ends when the line is
// over. Without that program nothing is heard, `speak` says so, and the stage only writes the
// line.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: voice

    readonly property string program: Quickshell.env("STRIX_SAY") || ""
    /// Settings › Sound switches it off (Desktop.voice, bound in Aperture.qml)
    property bool enabled: true
    /// In game mode nothing is said, unless he has opened Aperture himself
    readonly property bool hushed: Play.active && !Desks.apertureOpen
    /// The line is being heard
    readonly property bool speaking: proc.running && voice.began
    /// The line begins, and takes so many seconds; it is over; it could not be said
    signal started(real seconds)
    signal finished()
    signal failed()

    property bool began: false
    property bool halted: false
    property var next: null

    /// Reads `text` aloud in the voice of `who` (glados, wheatley, turrets ...), not before `wait`
    /// seconds are over; false when there is no voice
    function speak(text, wait, who) {
        if (!voice.enabled || voice.hushed || voice.program === "" || String(text).trim() === "") return false
        // A name of the staff is a word; anything else is read by GLaDOS
        const name = /^[a-z0-9-]+$/.test(String(who || "")) ? String(who) : "glados"
        voice.next = [voice.program, "--voice", name, "--wait", String(Math.max(0, Number(wait) || 0)), "--", String(text)]
        // One line at a time: the one that runs ends first
        if (proc.running) { voice.halted = true; proc.running = false }
        else voice.launch()
        return true
    }
    /// Who speaks without the speech model: GLaDOS has one of her own, Atlas and P-body do not talk
    readonly property var light: ["", "glados", "atlas", "pbody"]
    /// A line of `who` is near: starts the model behind the voices that are cast after a reference,
    /// so the line does not have to wait for it (packages/say, model.py). It ends by itself 90
    /// seconds after the last line and holds nothing until the next
    function warm(who) {
        if (voice.enabled && !voice.hushed && voice.program !== "" && voice.light.indexOf(String(who || "")) < 0)
            Quickshell.execDetached([voice.program, "--warm"])
    }
    // A game starts: the card is given back, a moment after the stage has stopped the line
    Timer { id: cooler; interval: 400; onTriggered: Quickshell.execDetached([voice.program, "--cool"]) }
    Connections {
        target: Play
        function onActiveChanged() { if (voice.hushed && voice.program !== "") cooler.restart() }
    }
    function launch() {
        voice.began = false
        proc.command = voice.next
        voice.next = null
        proc.running = true
    }
    function stop() {
        voice.next = null
        if (proc.running) { voice.halted = true; proc.running = false }
    }

    Process {
        id: proc
        stdout: SplitParser {
            onRead: line => {
                if (!line.startsWith("speaking")) return
                voice.began = true
                voice.started(parseFloat(line.slice(9)) || 0)
            }
        }
        onExited: {
            const halted = voice.halted, began = voice.began
            voice.halted = false
            voice.began = false
            if (voice.next) { voice.launch(); return }
            if (halted) return
            if (began) voice.finished()
            else voice.failed()
        }
    }
}
