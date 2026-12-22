// What the tools for the screen keep and made: the way colours are written, the sound of a
// recording, the colours picked last, the latest pictures and recordings, and what can be done with
// one of them. strix-capture (packages/desk) does the work; this asks it. Used by the choosing on
// the screen (Capture), the panels of the dock (ColourPanel, PicturesPanel, RecordingsPanel) and
// the messages (CaptureNote).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

Singleton {
    id: root

    // ---------------------------------------------------------------- what is kept
    /// { format, sound, last: { screen, x, y, w, h } }
    property var kept: ({})
    readonly property var formats: ["hex", "rgb", "hsl", "oklch"]
    readonly property string format: root.kept.format || "hex"
    readonly property var sounds: ["machine", "microphone", "none"]
    readonly property var soundNames: ["This PC", "Microphone", "None"]
    readonly property string sound: root.kept.sound || "machine"
    function keep(name, value) {
        root.kept = Object.assign({}, root.kept, { [name]: value })
        store.setText(JSON.stringify(root.kept))
    }
    FileView {
        id: store
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/strix/capture.json"
        printErrors: false
        blockWrites: true
        onLoaded: { try { root.kept = JSON.parse(text()) || {} } catch (e) { root.kept = {} } }
    }

    // ---------------------------------------------------------------- what was made
    /// { hex, rgb, hsl, oklch }, the newest first
    property var colours: []
    /// { path, at, size }, the newest first
    property var pictures: []
    property var recordings: []

    component Ask: Process {
        id: ask
        property string what
        command: ["strix-capture", ask.what].concat(ask.what === "colours" ? [] : ["list"])
        function again() { ask.running = false; ask.running = true }
        stdout: StdioCollector { onStreamFinished: { try { root[ask.what] = JSON.parse(text) } catch (e) {} } }
    }
    Ask { id: askColours; what: "colours" }
    Ask { id: askPictures; what: "pictures" }
    Ask { id: askRecordings; what: "recordings" }
    function loadColours() { askColours.again() }
    function loadPictures() { askPictures.again() }
    function loadRecordings() { askRecordings.again() }

    // ---------------------------------------------------------------- what can be done
    function run(...words) { Quickshell.execDetached(["strix-capture"].concat(words)) }
    /// Once the panel this was asked in is off the screen
    function soon(...words) { Popups.close(); wait.words = words; wait.restart() }
    Timer { id: wait; property var words: []; interval: Theme.durSlow + 60; onTriggered: root.run(...wait.words) }
    function copyColour(text) {
        Quickshell.execDetached(["wl-copy", "--", text])
        Sounds.play("copy")
        Pill.say("pipette", text)
    }
    function forgetColour(colour) {
        root.colours = root.colours.filter(c => c.hex !== colour.hex)
        root.run("colours", "forget", colour.hex)
    }

    function show(path) { Quickshell.execDetached(["xdg-open", path]) }
    function showFolder(path) { Quickshell.execDetached(["xdg-open", path.slice(0, path.lastIndexOf("/"))]) }
    function copy(path) {
        root.run("copy", path)
        Sounds.play("copy")
        Pill.say("copy", "Copied")
    }
    function trash(path) {
        root.pictures = root.pictures.filter(f => f.path !== path)
        root.recordings = root.recordings.filter(f => f.path !== path)
        root.run("trash", path)
        Sounds.play("remove")
        Pill.say("trash-2", "In the trash")
    }

    /// "Today 14:03", "Yesterday 09:20", "12 Dec 17:41" of a time in seconds
    function when(at) {
        const time = new Date(at * 1000), now = new Date()
        const days = Math.round((new Date(now.getFullYear(), now.getMonth(), now.getDate()) - new Date(time.getFullYear(), time.getMonth(), time.getDate())) / 86400000)
        return (days === 0 ? "Today" : days === 1 ? "Yesterday" : Qt.formatDate(time, "d MMM")) + " " + Qt.formatTime(time, "HH:mm")
    }
    function weight(bytes) {
        return bytes < 1e6 ? Math.ceil(bytes / 1000) + " kB" : bytes < 1e7 ? (bytes / 1e6).toFixed(1) + " MB"
            : bytes < 1e9 ? Math.floor(bytes / 1e6) + " MB" : (bytes / 1e9).toFixed(1) + " GB"
    }
}
