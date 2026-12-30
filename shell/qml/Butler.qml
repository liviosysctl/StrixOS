// What the assistant of Strix is doing, for every face of him: the head in the bar (Bar), his panel (ButlerPanel), his
// widget (widgets/ButlerWidget) and the small display on the desk (strix-taby). This is the one place that brings
// together what happens on the desktop and in the window with the chat, so all of them show the same.
//
// It says so in lines, the same to all: "mood thinking", "band gold cream", "bring letter 2" (packages/butler/core
// understands them). A face asks with `greet` for how things stand and listens to `said` from then on. No line holds a
// name, a title or a word of anybody. What he does the window tells; every few minutes it is asked what waits in the chats
//   qs -c strix ipc call butler doing thinking | once done | waits 2 | fresh 1 | called NAME | front yes
//
// What lasts, the first one that is true: a game (he keeps still), the locked screen (he sleeps), something critical,
// what he does in the chat, a job of this machine, the timer, music, rain and snow, and otherwise rest.
// Settings › Assistant switches him off, or only the parts of him that move; ~/.config/strix/butler.json keeps it.
// (No brace in these lines: Quickshell takes a file for a singleton only by what stands before one.)
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Strix
import qs.widgets.read
import "JobWords.js" as Words

Singleton {
    id: root

    // ------------------------------------------------------------ what is set

    /// He is on the desktop at all
    property bool on: true
    /// He does things of his own while nothing goes on: reads, has tea, plays chess
    property bool lives: true
    /// He brings what is new, and shows it
    property bool brings: true
    /// He moves to the music
    property bool dances: true
    /// The small display on the desk shows him too (packages/butler/line)
    property bool desk: false

    readonly property var kept: ["on", "lives", "brings", "dances", "desk"]
    function set(key, value) {
        root[key] = value
        const all = {}
        for (const k of root.kept) all[k] = root[k]
        store.setText(JSON.stringify(all, null, 2) + "\n")
    }
    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/butler.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let read = {}
            try { read = JSON.parse(text()) } catch (e) { return }
            for (const k of root.kept) if (typeof read[k] === "boolean") root[k] = read[k]
        }
    }

    // ------------------------------------------------------------ the window with the chat

    /// His name, as the service gives it; before that the one this system gives him
    property string name: Quickshell.env("STRIX_ASSISTANT") || "Butler"
    // One without a name of his own is "the butler" there: then he keeps the one he has here
    function called(name) { if (typeof name === "string" && name !== "" && !name.startsWith("the ")) root.name = name.slice(0, 40) }
    /// The window with the chat is installed
    property bool chat: false
    /// What he does there, and how far it is where that is known
    property string doing: "rest"
    property real share: -1
    /// Cards that want a yes or a no, and what is finished and nobody has looked at yet
    property int waits: 0
    property int fresh: 0
    /// The chat is in front and seen: then he does not ask here too
    property bool front: false

    readonly property var doings: ["rest", "listening", "thinking", "searching", "writing", "asking", "working"]
    // The window says it again every 20 seconds: one that fell over is forgotten
    Timer { id: forget; interval: 60000; onTriggered: { root.doing = "rest"; root.share = -1; root.front = false } }
    // A question that nobody answers does not stay on the face, only in the band
    property bool asksLong: false
    Timer { id: patience; interval: 30000; onTriggered: root.asksLong = true }
    onDoingChanged: {
        root.asksLong = false
        if (root.doing === "asking") patience.restart(); else patience.stop()
    }

    /// Opens the chat: the one there is, or a new talk with words and files. He reads them once they are sent there
    function open() { if (root.chat) Quickshell.execDetached(["uwsm", "app", "--", "strix-app-pc", "chat"]) }
    function ask(words, files) {
        if (!root.chat) return
        if (words && !root.fits(words)) return
        const command = ["uwsm", "app", "--", "strix-app-pc", "ask"]
        for (const file of files || []) command.push("--file", file)
        Quickshell.execDetached(command.concat("--", words ? [words] : []))
    }

    /// Words go along as one argument, and Linux takes 128 KiB for one
    function fits(words) {
        const most = 120000
        if (words.length * 3 <= most) return true
        let bytes = 0
        for (let i = 0; i < words.length && bytes <= most; i++) {
            const unit = words.charCodeAt(i)
            // Half of a pair of two that take four bytes together
            bytes += unit < 0x80 ? 1 : unit < 0x800 || unit >= 0xd800 && unit < 0xe000 ? 2 : 3
        }
        return bytes <= most
    }

    Process {
        command: ["sh", "-c", "command -v strix-app-pc"]
        running: true
        onExited: code => { root.chat = code === 0; if (root.chat) look.running = true }
    }
    // The window is closed most of the time, and an answer may be finished meanwhile
    Process {
        id: look
        command: ["strix-app-pc", "look"]
        stdout: StdioCollector {
            onStreamFinished: {
                let told = null
                try { told = JSON.parse(text) } catch (e) { return }
                root.called(told.name)
                // "{}" says that nobody knows: signed out, or the homelab is out of reach. What was known stays
                if (typeof told.waits === "number") root.waits = told.waits
                if (typeof told.fresh === "number") root.fresh = told.fresh
            }
        }
    }
    Timer { interval: 180000; repeat: true; running: root.on && root.chat && !root.locked && !Play.active && !forget.running; onTriggered: look.running = true }

    IpcHandler {
        target: "butler"
        function called(name: string): void { root.called(name) }
        function doing(what: string): void {
            const [word, share] = what.split(" ")
            if (root.doings.indexOf(word) < 0) return
            const part = Number(share)
            root.share = word === "working" && share !== undefined && part >= 0 && part <= 1 ? part : -1
            root.doing = word
            if (word === "rest" && !root.front) forget.stop(); else forget.restart()
        }
        function once(what: string): void { if (["done", "fault", "nod", "shake"].indexOf(what) >= 0) root.happens(what) }
        function waits(count: string): void { root.waits = Math.max(0, parseInt(count) || 0) }
        function fresh(count: string): void { root.fresh = Math.max(0, parseInt(count) || 0) }
        function front(yes: string): void { root.front = yes === "yes"; if (root.front) forget.restart() }
        /// Opens the chat, as Super A does; without the window his panel
        function open(): void { if (root.chat) root.open(); else Popups.toggle("butler", Popups.here()) }
        /// What he does right now, and the cards in his hat
        function state(): string { return [root.mood].concat(root.cards).join(" ") }
    }

    // ------------------------------------------------------------ the desktop

    /// The screen is locked (shell.qml), a newer version of the system is ready (Bar)
    property bool locked: false
    property bool update: false

    /// What has a face or a sound of its own already says nothing new here
    readonly property var passing: ["Capture", "Timer", "Widgets"]
    readonly property var critical: Notifs.list.filter(n => n.urgency === NotificationUrgency.Critical)
    readonly property var letters: Notifs.list.filter(n => n.urgency !== NotificationUrgency.Critical && root.passing.indexOf(n.appName) < 0)
    /// The messages that were there when somebody last looked
    property var known: []
    readonly property int unread: root.letters.filter(n => root.known.indexOf(n.id) < 0).length
    /// What is finished in the chat counts with them, until it was seen here or there
    property int freshSeen: 0
    onFreshChanged: { if (root.fresh < root.freshSeen) root.freshSeen = root.fresh }
    readonly property int news: root.unread + Math.max(0, root.fresh - root.freshSeen)
    property bool updateSeen: false
    onUpdateChanged: { root.updateSeen = false; if (root.update) root.carries("parcel", 1) }
    property bool rang: false

    /// Somebody has looked at what is new
    function seen() {
        root.known = root.letters.map(n => n.id)
        root.freshSeen = root.fresh
        root.updateSeen = true
        root.rang = false
    }
    Connections { target: Popups; function onCurrentChanged() { if (Popups.current === "notifications" || Popups.current === "butler") later.restart() } }
    Timer { id: later; interval: 1500; onTriggered: root.seen() }

    /// Something critical came just now: he rings for half a minute, then the red card stays
    property bool rings: false
    Timer { id: ringing; interval: 30000; onTriggered: root.rings = false }
    property int alarms: 0
    onCriticalChanged: {
        const count = root.critical.length
        if (count > root.alarms) { root.rings = true; ringing.restart(); root.carries("bell", 1) }
        if (count === 0) root.rings = false
        root.alarms = count
    }

    /// The timer of the desktop, and a job of this machine
    readonly property bool counts: DeskBoard.timerRunning
    readonly property real left: DeskBoard.timerTotal > 0 ? DeskBoard.timerLeft / DeskBoard.timerTotal : 0
    Connections { target: DeskBoard; function onTimerOver() { root.rang = true; root.carries("watch", 1) } }
    readonly property bool updating: Updater.busy
    readonly property real updated: Updater.job.state ? Words.share(Updater.job.state) : -1
    property double updatingSince: 0
    onUpdatingChanged: {
        if (root.updating) { root.updatingSince = Date.now(); return }
        const job = Updater.job.state
        if (!job || !job.end || job.end.code !== 0) return
        root.happens(Date.now() - root.updatingSince > 600000 ? "cheer" : "done")
    }

    /// The weather of a widget, if one stands on the desktop: only that it has begun, for ten minutes
    readonly property string falls: {
        for (const place in Weather.answers) {
            if (!(Weather.wanted[place] > 0)) continue
            const code = Weather.answers[place].now.code
            return code >= 71 && code <= 77 || code === 85 || code === 86 ? "snow" : code >= 51 ? "rain" : ""
        }
        return ""
    }
    property bool falling: false
    // What falls already when the shell comes has not just begun
    property bool settled: false
    Timer { running: true; interval: 60000; onTriggered: root.settled = true }
    onFallsChanged: { root.falling = root.settled && root.falls !== ""; if (root.falling) dries.restart() }
    Timer { id: dries; interval: 600000; onTriggered: root.falling = false }

    readonly property bool plays: root.dances && Spectrum.playing

    // ------------------------------------------------------------ what lasts

    readonly property string mood: Play.active ? "quiet"
        : root.locked ? "asleep"
        : root.rings ? "alarm"
        : root.doing === "asking" && !root.asksLong && !root.front ? "asking"
        : ["searching", "writing", "thinking", "listening", "working"].indexOf(root.doing) >= 0 ? root.doing
        : root.updating ? "working"
        : root.counts ? "timer"
        : root.plays ? "music"
        : root.falling ? root.falls
        : "rest"
    /// Do not disturb, or less motion: only small things
    readonly property bool hushed: Notifs.quiet || !Desktop.motion

    /// The cards in his hat: something is down, something wants a yes or a no, something is new
    readonly property var cards: [root.critical.length > 0 ? "red" : "", root.waits > 0 ? "gold" : "",
        root.news > 0 || root.rang || root.update && !root.updateSeen ? "cream" : ""].filter(c => c !== "")
    readonly property string band: ["band"].concat(root.cards).join(" ")

    // ------------------------------------------------------------ the lines

    /// One line for every face
    signal said(string line)
    /// So many faces move at this moment: the loudness of the music is read only for them and the display on the desk
    property int watched: 0
    Binding { target: Spectrum; property: "forButler"; value: root.mood === "music" && (root.watched > 0 || root.deskThere && Desktop.motion) }
    Connections {
        target: Spectrum
        enabled: Spectrum.forButler
        function onValuesChanged() {
            const all = Spectrum.values
            if (all.length > 0) root.said("loud " + Math.sqrt(all.reduce((a, b) => a + b, 0) / all.length).toFixed(3))
        }
    }

    readonly property string far: root.mood === "working" ? "progress " + (root.doing === "working" ? root.share : root.updated).toFixed(3)
        : root.mood === "timer" ? "left " + root.left.toFixed(4) : ""
    onFarChanged: if (root.far !== "") root.said(root.far)
    onMoodChanged: root.said("mood " + root.mood)
    onBandChanged: root.said(root.band)
    onHushedChanged: root.said("still " + (root.hushed ? "yes" : "no"))
    SystemClock { id: clock; precision: SystemClock.Hours; onHoursChanged: root.said("hour " + clock.hours) }

    /// Something that happens once
    function happens(what) { if (root.mood !== "quiet" && root.mood !== "asleep") root.said("mood " + what) }
    /// He brings something. Whoever wants no disturbance finds it in the band
    function carries(thing, count) { if (root.brings && !Notifs.hushed && !root.locked) root.said("bring " + thing + " " + count) }

    property int carried: 0
    // A few at once are brought together
    onNewsChanged: {
        if (root.news > root.carried) gather.restart()
        root.carried = root.news
    }
    Timer { id: gather; interval: 400; onTriggered: if (root.news > 0) root.carries("letter", Math.min(3, root.news)) }
    onWaitsChanged: { if (root.waits > root.asked && !root.front) root.carries("cards", root.waits); root.asked = root.waits }
    property int asked: 0

    // The first time on a day that somebody unlocks, he lifts his hat; after that he only wakes up
    property string greeted: ""
    onLockedChanged: {
        if (root.locked) return
        const now = new Date(), day = Qt.formatDate(now, "yyyy-MM-dd")
        if (now.getHours() < 6 || root.greeted === day) return
        root.greeted = day
        welcome.restart()
    }
    Timer { id: welcome; interval: 1800; onTriggered: root.happens("greeting") }

    /// How things stand, for a face that has just come
    function greet(tell) {
        tell("hour " + clock.hours)
        tell("still " + (root.hushed ? "yes" : "no"))
        if (root.far !== "") tell(root.far)
        tell(root.band)
        tell("mood " + root.mood)
    }

    // ------------------------------------------------------------ in words

    /// What he does, in one line for whoever cannot see it or wonders
    readonly property string words: root.mood === "quiet" ? "Keeps still while you play"
        : root.critical.length > 0 ? (root.critical.length === 1 ? "Something needs you" : root.critical.length + " things need you")
        : root.mood === "searching" ? "Looks something up"
        : root.mood === "writing" ? "Writes"
        : root.mood === "thinking" ? "Thinks"
        : root.mood === "listening" ? "Listens"
        : root.mood === "working" ? (root.doing === "working" ? "Works on something" : "Watches over the update")
        : root.waits > 0 ? (root.waits === 1 ? "Waits for a yes or a no" : "Waits for " + root.waits + " answers from you")
        : root.mood === "timer" ? "Keeps an eye on the timer"
        : root.news > 0 ? (root.news === 1 ? "Has something new for you" : "Has " + root.news + " new things for you")
        : root.mood === "music" ? "Listens to the music"
        : root.mood === "rain" ? "It has begun to rain" : root.mood === "snow" ? "It has begun to snow"
        : "At your service"

    // ------------------------------------------------------------ the display on the desk

    /// It is there and shows him
    property bool deskThere: false
    Process {
        id: desk
        command: ["strix-taby"]
        /// It has the accent of the desktop. Its ground is black, whatever the theme
        function colour() { desk.write("accent " + String(root.accent).slice(-6) + "\n") }
        running: root.on && root.desk
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (line === "there") { root.deskThere = true; desk.colour(); root.greet(l => desk.write(l + "\n")) }
                else if (line === "gone") root.deskThere = false
                else if (line === "seen") root.seen()
            }
        }
        onExited: { root.deskThere = false; if (root.on && root.desk) again.restart() }
    }
    Timer { id: again; interval: 30000; onTriggered: desk.running = root.on && root.desk }
    Connections { target: root; enabled: root.deskThere; function onSaid(line) { desk.write(line + "\n") } }
    readonly property color accent: Theme.accent
    onAccentChanged: if (root.deskThere) desk.colour()
}
