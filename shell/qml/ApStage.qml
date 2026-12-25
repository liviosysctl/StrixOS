pragma Singleton
// The stage of Aperture: what the assistant shows there, one scene after the other, so that
// one can watch it being made. A scene is one prepared thing the sheet can do; the assistant
// says in words what should be seen, the small model picks the scenes for it (director.rs in the
// service), and they arrive here as a list of cues:
//
//   say      { who, text, mood }            someone speaks: the line is spoken and written; a
//                                           gong opens it when the stage was quiet before
//   focus    { machine, note, tone }        one machine of the building is marked, with a note
//   card     { title, kind, lines, … }      a card is built beside the building, line by line
//   load     { label, seconds, kind,        something is in progress: GLaDOS presses the
//              machine }                      button of the test chamber and its scene plays
//                                           there with the portals (ApPortalScene3D says
//                                           which kind is which scene: start, push, pull,
//                                           deploy, snapshot, backup, restore, sync, health,
//                                           login, search, connect, bots, build); without a
//                                           kind it is found in the label's words, else it is
//                                           the calm one, start. A restart of a machine
//                                           (kind restart, machine) plays at its cabinet.
//   arrange  { tile, x, y, w, h }           a tile moves or changes its size
//   point    { at, press }                  GLaDOS's own pointer goes somewhere and may press:
//                                           "machine:DEG-CI-01", "tile:todos", "belt" or "cards"
//   clear    { what }                       cards, focus or all go away
//   wait     { seconds }                    a pause
//
// What GLaDOS marks, starts or moves she does by hand: her pointer (ApCursor) travels there and
// presses, and only then it happens. So one sees who did it.
//
// The stage only keeps what is to be seen (caption, focus, cards, load, hand); the sheet draws it
// (ApSheet, ApScene, ApContent) and, with the sheet closed, the announcer on the desktop does.
import QtQuick
import Quickshell

Singleton {
    id: stage

    readonly property var known: ["say", "focus", "card", "load", "arrange", "point", "clear", "wait"]
    /// The cues that still come, and the one that plays
    property var queue: []
    property var now: null
    readonly property bool playing: now !== null

    // ------------------------------------------------------------------ What is to be seen
    /// Who speaks and what: { who, text, mood }; `typed` is how many letters stand already
    property var caption: null
    readonly property real typed: ApStyle.calm && written > 0 && caption ? caption.text.length : written
    property real written: 0
    /// While the voice is heard, or the line is being written
    readonly property bool speaking: caption !== null && (ApVoice.speaking === true || typing.running === true)
    /// { machine, note, tone }
    property var focus: null
    /// [{ id, title, kind, lines, number, unit, note, built }]: `built` goes from 0 to 1 while
    /// the card is made
    property var cards: []
    /// { label, kind, machine }
    property var load: null
    /// How many of the sheet's figures in three dimensions may be there: Aperture counts it up one
    /// by one once the sheet stands, and back to nothing when it has gone (ApGhost stands in
    /// meanwhile). 1 GLaDOS, 2 the building, 3 the core of the staff note, 4 the small pictures
    /// of the notes. Without Aperture (the rig) all at once.
    property int wave: 9
    /// The kind of a wait by the words of its label, for a load that does not say its kind
    function loadKind(label) {
        const t = String(label || "").toLowerCase()
        const words = [["restart", /restart|reboot/], ["push", /\bpush/], ["pull", /\bpull|\bfetch|\bclon/], ["deploy", /deploy|roll ?out|release|\bship/],
            ["snapshot", /snapshot/], ["restore", /restor|recover/], ["backup", /back ?up|offsite|archiv/], ["sync", /sync|replica/],
            ["health", /health|check|\bping|probe|uptime/], ["login", /log ?in|sign ?in|auth|unlock|password|\bkey/],
            ["search", /search|\bfind|look(ing)? (for|up)|query|scan/], ["connect", /connect|tunnel|vpn|\bssh\b|\blink/],
            ["bots", /\bbots?\b|\bcores?\b|staff|talk|asks? /], ["build", /build|compil|\bnix\b|bundle/], ["start", /start|boot|launch|open/]]
        for (const w of words) if (w[1].test(t)) return w[0]
        return "start"
    }
    readonly property var loadKinds: ["start", "restart", "push", "pull", "deploy", "snapshot", "backup", "restore", "sync", "health", "login", "search", "connect", "bots", "build"]
    /// Where GLaDOS's pointer is wanted: { at }, a thing of the sheet by its name (see `point`);
    /// null when she does not need it. `pressed` counts her clicks
    property var hand: null
    property int pressed: 0
    /// How long the pointer takes to get anywhere, in ms: what it presses happens after that
    readonly property int reachTime: 760
    /// Sends the pointer to `at`; when it is there it presses, and `then` happens
    function reach(at, then) {
        stage.hand = { at: String(at) }
        travel.then = then || null
        travel.restart()
    }
    Timer {
        id: travel
        property var then: null
        interval: stage.reachTime
        onTriggered: {
            stage.pressed += 1
            const run = then
            then = null
            // What it presses makes its own sound when it lands; a press on nothing clicks
            if (run) run()
            else stage.sound("click")
        }
    }

    /// A sound of the stage: chime, type, place; and lower and raise, the hydraulics, which
    /// whoever lets a figure down or pulls it up asks for (ApSheet, ApAnnouncer). Sounds plays it
    signal sound(string name)
    /// A motor of a figure is heard, and how loud: 1 as loud as it was made (ApMotors)
    signal motor(string name, real level)
    /// The gong has rung for what is being said: it rings again when the stage has been quiet
    property bool rung: false
    /// When it last rang, in ms. Who comes down to speak waits for `gongLead` after it, so one
    /// hears the gong first and the hanger after it, not both at once
    property real rungAt: 0
    readonly property int gongLead: 500
    /// How long who is wanted now should wait before it moves, in ms
    function patience() { return Date.now() - stage.rungAt < 200 ? stage.gongLead : 1 }
    /// The sheet is up: GLaDOS hangs there already and need not come down to speak (ApSheet)
    property bool sheetUp: false
    /// A tile is to move: { tile, x, y, w, h } (ApModel does it)
    signal arranged(var cue)
    /// Cues came that need the sheet: it should come down
    signal sheetWanted()

    /// Plays these cues after the ones that still run; returns how many it took
    function play(cues) {
        const list = (Array.isArray(cues) ? cues : []).filter(c => c && stage.known.indexOf(c.scene) >= 0).slice(0, 12)
        if (list.length === 0) return 0
        // While Livio plays nothing comes down onto his game (Play)
        if (Play.active && !Desks.apertureOpen) return 0
        if (list.some(c => c.scene !== "say" && c.scene !== "wait")) stage.sheetWanted()
        stage.queue = stage.queue.concat(list)
        // The voice of the first of the staff to speak is made ready while the gong rings
        const cast = list.find(c => c.scene === "say" && ApVoice.light.indexOf(String(c.who || "")) < 0)
        if (cast) ApVoice.warm(cast.who)
        leave.stop()
        if (!stage.now) stage.step()
        return list.length
    }
    function stop() {
        stage.queue = []
        stage.now = null
        // Nothing that was under way may still happen, or move on what is played next
        for (const t of [typing, hold, start, keys, patter, chirp, building, leave, unload, overdue]) t.stop()
        travel.stop()
        travel.then = null
        if (building.card !== "") { stage.cards = stage.cards.map(k => k.id === building.card ? Object.assign({}, k, { built: 1 }) : k); building.card = "" }
        stage.swept()
        ApVoice.stop()
        stage.caption = null
        stage.load = null
        stage.hand = null
        stage.rung = false
    }

    function step() {
        if (stage.queue.length === 0) {
            stage.now = null
            // The speaker stays a moment, then goes
            leave.interval = 2600
            leave.restart()
            return
        }
        const c = stage.queue[0]
        stage.queue = stage.queue.slice(1)
        stage.now = c
        // What was said does not stand over what is shown next
        if (c.scene !== "say" && c.scene !== "wait" && stage.caption) { leave.interval = 900; leave.restart() }
        if (c.scene === "say") stage.say(c)
        else if (c.scene === "focus") {
            const focus = { machine: String(c.machine || ""), note: String(c.note || "").slice(0, 160), tone: c.tone || "info" }
            stage.reach("machine:" + focus.machine, () => { stage.focus = focus; stage.sound("place") })
            stage.after(stage.reachTime + 1800 + focus.note.length * 28)
        } else if (c.scene === "card") {
            // She does not press a card into being: the pointer waits where it is built
            stage.hand = { at: "cards" }
            stage.card(c)
        } else if (c.scene === "load") {
            stage.reach("belt", () => {
                stage.sound("click")
                const label = String(c.label || "").slice(0, 60)
                const kind = stage.loadKinds.indexOf(String(c.kind || "")) >= 0 ? String(c.kind) : stage.loadKind(label)
                stage.load = { label: label, kind: kind, machine: String(c.machine || "") }
                unload.interval = Math.max(2, Math.min(30, Number(c.seconds) || 8)) * 1000
                unload.restart()
            })
            stage.after(stage.reachTime + 500)
        } else if (c.scene === "arrange") {
            stage.reach("tile:" + String(c.tile || ""), () => { stage.arranged(c); stage.sound("place") })
            stage.after(stage.reachTime + 650)
        } else if (c.scene === "point") {
            if (c.press === false) { stage.hand = { at: String(c.at || "") }; stage.after(stage.reachTime + 300) }
            else { stage.reach(String(c.at || ""), null); stage.after(stage.reachTime + 600) }
        } else if (c.scene === "clear") {
            const what = c.what || "all"
            // The cards leave as they came, then the list is emptied
            if ((what === "cards" || what === "all") && stage.cards.length > 0) { stage.leaving = true; gone.restart() }
            if (what === "focus" || what === "all") stage.focus = null
            if (what === "all") stage.load = null
            stage.after(350)
        } else stage.after(Math.max(0.2, Math.min(6, Number(c.seconds) || 1)) * 1000)
    }
    function after(ms) { hold.interval = ms; hold.restart() }

    // ------------------------------------------------------------------ say
    function say(c) {
        const before = stage.caption
        leave.stop()
        stage.written = 0
        // The gong rings before anyone moves: it is rung before the line says who speaks
        const gong = !stage.rung
        stage.closed = false
        if (gong) { stage.rung = true; stage.rungAt = Date.now(); stage.sound("chime") }
        stage.caption = { who: String(c.who || "glados"), text: String(c.text || "").slice(0, 400), mood: c.mood || "calm" }
        const again = before !== null && before.who === stage.caption.who
        // Who speaks next has to come down first, after the gong if it rings; the same speaker
        // goes on at once, and GLaDOS on the sheet hangs there already
        // Atlas and P-body walk in from below on their own legs, which takes longer
        const walks = stage.walkers.indexOf(stage.caption.who) >= 0
        // and on the desktop they walk out again before the next one comes down
        const leaves = before !== null && !again && !stage.sheetUp && stage.walkers.indexOf(before.who) >= 0 ? 1200 : 0
        const lead = leaves + (again ? 250 : walks ? 3800 + (gong ? stage.gongLead : 0) : gong ? 1500 + stage.gongLead : !(stage.sheetUp && stage.caption.who === "glados") ? 1500 : 700)
        // The voice makes the line meanwhile and says when it begins; without a voice the
        // line is written when that time is over
        // They do not talk, as in the games: the line is written and they chirp along (write)
        if (!walks && ApVoice.speak(stage.caption.text, lead / 1000, stage.caption.who)) { start.interval = lead + 8000; start.restart() }
        else { start.interval = lead; start.restart() }
    }
    /// The line is written: in `ms` where it is heard, else a little faster than one reads
    function write(ms) {
        if (!stage.caption) return
        start.stop()
        typing.to = stage.caption.text.length
        typing.duration = ms > 0 ? Math.max(400, ms * 0.97) : Math.max(400, stage.caption.text.length * 34)
        typing.restart()
        if (ms > 0) { overdue.interval = ms + 6000; overdue.restart() }
        if (ms <= 0 && stage.walkers.indexOf(stage.caption.who) >= 0) { stage.chirps = Math.max(1, Math.min(5, Math.round(stage.caption.text.split(/\s+/).length / 3))); chirp.interval = 300; chirp.restart() }
        else if (ms <= 0) patter.restart()
    }
    /// The two who do not talk but chirp, in their own sounds from the game (sounds.sh)
    readonly property var walkers: ["atlas", "pbody"]
    /// How many chirps the line still has: one for every three words, five at most
    property int chirps: 0
    Timer {
        id: chirp
        onTriggered: {
            if (!stage.caption || stage.chirps <= 0 || !typing.running) return
            stage.sound(stage.caption.who + "-talk")
            stage.chirps--
            interval = Math.max(500, typing.duration / Math.max(1, stage.chirps + 1)) * (0.8 + 0.4 * Math.random())
            restart()
        }
    }
    // A voice that began and does not end (the sound has gone away): the stage goes on without it
    Timer {
        id: overdue
        onTriggered: if (stage.now && stage.now.scene === "say") { ApVoice.stop(); stage.after(500) }
    }
    // Without a voice, or with one that does not begin
    Timer { id: start; onTriggered: stage.write(0) }
    NumberAnimation {
        id: typing
        target: stage
        property: "written"
        from: 0
        onFinished: stage.saidWhen()
    }
    // The keys under a line that is only written
    Timer { id: patter; interval: 720; repeat: true; triggeredOnStart: true; onTriggered: if (typing.running || building.running) stage.sound("type"); else stop() }
    Connections {
        target: ApVoice
        function onStarted(seconds) { if (stage.now && stage.now.scene === "say") stage.write(seconds * 1000) }
        function onFinished() { stage.saidWhen() }
        function onFailed() { if (stage.now && stage.now.scene === "say" && !typing.running) stage.write(0) }
    }
    /// The line is over when it is written and no longer heard
    function saidWhen() {
        if (!stage.now || stage.now.scene !== "say" || typing.running || ApVoice.speaking) return
        overdue.stop()
        const more = stage.queue.length > 0 && stage.queue[0].scene === "say"
        // As in the games, the announcement that was opened with a ding is closed with one
        if (!more && stage.rung && !stage.closed) { stage.closed = true; stage.sound("chime-off") }
        stage.after(more ? 500 : 1300)
    }
    /// The closing ding has been rung for this announcement
    property bool closed: false
    Timer { id: hold; onTriggered: stage.step() }
    Timer {
        id: leave
        interval: 2600
        onTriggered: {
            stage.caption = null
            if (!stage.playing) { calm.restart(); stage.rung = false; stage.hand = null }
        }
    }
    // A mark on a machine does not stay for ever
    Timer { id: calm; interval: 14000; onTriggered: if (!stage.playing) stage.focus = null }
    Timer { id: unload; onTriggered: stage.load = null }
    // A game starts: whoever is down on the desktop goes up at once (Play)
    Connections {
        target: Play
        function onActiveChanged() { if (Play.active && !Desks.apertureOpen) stage.stop() }
    }

    // ------------------------------------------------------------------ card
    property int serial: 0
    /// The cards are on their way out of the picture
    property bool leaving: false
    Timer { id: gone; interval: 380; onTriggered: stage.swept() }
    function swept() {
        gone.stop()
        if (!stage.leaving) return
        stage.cards = []
        stage.leaving = false
    }
    function card(c) {
        // One that comes while the others leave does not leave with them
        stage.swept()
        stage.serial += 1
        const lines = (Array.isArray(c.lines) ? c.lines : []).slice(0, 8).map(l => String(l).slice(0, 120))
        const card = {
            id: String(c.id || "c" + stage.serial), title: String(c.title || "").slice(0, 60),
            kind: ["list", "steps", "number", "text"].indexOf(c.kind) >= 0 ? c.kind : "list", lines: lines,
            number: c.number === undefined ? "" : String(c.number).slice(0, 12), unit: String(c.unit || "").slice(0, 12),
            note: String(c.note || "").slice(0, 200), built: 0
        }
        // A card with the id of one that stands takes its place
        stage.cards = stage.cards.filter(k => k.id !== card.id).concat([card])
        stage.sound("place")
        building.card = card.id
        building.duration = 700 + lines.length * 420 + (card.note.length + card.number.length) * 22
        building.restart()
        // The keys set in a moment after the card has landed, not on top of it
        patter.stop()
        keys.restart()
    }
    Timer { id: keys; interval: 260; onTriggered: patter.restart() }
    property real built: 0
    NumberAnimation {
        id: building
        property string card: ""
        target: stage
        property: "built"
        from: 0; to: 1
        onFinished: {
            stage.cards = stage.cards.map(k => k.id === building.card ? Object.assign({}, k, { built: 1 }) : k)
            building.card = ""
            stage.after(500)
        }
    }
    /// How far a card is built: the one in the making follows `built`
    function builtOf(card) { return card.id !== building.card ? card.built : ApStyle.calm && stage.built > 0 ? 1 : stage.built }
    function removeCard(id) { stage.cards = stage.cards.filter(k => k.id !== id) }
}
