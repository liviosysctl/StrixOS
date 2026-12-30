// What the window Workshop knows, from its helper (packages/workshop): the runs, what waits, the sessions and the usage.
// And what is open in the window.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "WorkshopWords.js" as Words

Singleton {
    id: root

    // ------------------------------------------------------------ what is open
    /// The tile that is enlarged: tests, waiting, sessions, past or usage. Empty on the dashboard
    property string page: ""
    /// The machine that is enlarged in the run
    property string machine: ""
    onPageChanged: { if (page !== "tests") machine = ""; if (page !== "waiting" || !asked) choose() }
    function back() { if (machine !== "") machine = ""; else page = "" }
    function ask(id) { card = id; page = "waiting" }
    function talk(id) { session = id; page = "sessions" }

    // ------------------------------------------------------------ the helper
    property int last: 0
    property var waiting: ({})
    signal failed(string text)
    /// ask({ do: "stop", run }, answer => …); without `otherwise` the window says what went wrong
    function request(what, then, otherwise) {
        const id = ++last
        waiting[id] = { then: then, otherwise: otherwise }
        helper.write(JSON.stringify(Object.assign({ id: id }, what)) + "\n")
    }
    function heard(line) {
        let said
        try { said = JSON.parse(line) } catch (e) { return }
        if (said.ev === "runs") { whole = said.now.whole; past = said.now.brief; known = said.now.steps; read = true }
        else if (said.ev === "cards") { cards = said.now; if (page !== "waiting" || card === "") choose() }
        else if (said.ev === "sessions") sessions = said.now
        else if (said.ev === "usage") usage = said.now
        else if (waiting[said.id]) {
            const w = waiting[said.id]
            delete waiting[said.id]
            if (said.error === undefined) w.then?.(said.ok); else if (w.otherwise) w.otherwise(said.error); else failed(said.error)
        }
    }
    Process {
        id: helper
        command: [Quickshell.env("WORKSHOP_HELPER") || "strix-workshop", "window"]
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: line => root.heard(line) }
        // Whoever waits for a word from it waits in vain
        onExited: {
            const all = Object.values(root.waiting)
            root.waiting = {}
            for (const w of all) (w.otherwise ?? root.failed)("The program behind this window has ended. It starts anew")
            again.start()
        }
    }
    Timer { id: again; interval: 2000; onTriggered: helper.running = true }

    // ------------------------------------------------------------ the runs
    /// It has said once what there is
    property bool read: false
    /// The newest run of each repository, the newest first; then the last fifty in short, the oldest first
    property var whole: []
    property var past: []
    /// The names of the steps of a machine, from the last time it went through all of them
    property var known: []
    property string repo: ""
    readonly property var names: whole.map(r => r.name).sort()
    readonly property var of: whole.find(r => r.name === repo) ?? whole[0] ?? null
    /// Which run is started next
    property string kind: "main"
    readonly property string shown: of ? of.id + of.kind : ""
    onShownChanged: { machine = ""; if (of) kind = of.kind }
    /// The kinds of runs its repository has
    readonly property var kinds: Words.kinds.filter(k => of?.kinds?.length > 0 ? of.kinds.includes(k.id) : k.id !== "large")

    property real now: Date.now()
    Timer { interval: 1000; repeat: true; running: true; triggeredOnStart: true; onTriggered: root.now = Date.now() }

    readonly property bool runs: !!of && !of.end
    readonly property bool bad: of?.result === "failed"
    readonly property bool gaming: runs && of.waits === "game"
    /// The card that asks for a yes to what was tested here
    readonly property var wanted: of?.result === "green" ? open.find(c => c.ask.kind === "yes" && (c.ask.commits ?? []).some(x => same(x[0], of.commit))) ?? null : null
    function same(a, b) { return a.length >= 7 && b.length >= 7 && (a.startsWith(b) || b.startsWith(a)) }
    readonly property real t: of ? ((of.end ?? now) - of.at) / 1000 : 0
    readonly property var live: { const all = {}; for (const f of of?.fields ?? []) all[f.id] = f; return all }

    /// waiting, running, passed or failed
    function stateOf(field) {
        if (!field) return "waiting"
        if (field.id === "yes" && !field.state) return wanted ? "running" : "waiting"
        return field.state === "ok" ? "passed" : field.state === "failed" ? "failed" : field.state === "begins" && runs ? "running" : "waiting"
    }
    function spent(field) { return field?.begin ? Math.max(0, ((field.end ?? (runs ? now : of.end)) - field.begin) / 1000) : 0 }
    /// The steps of a machine, also those that are still to come where their names are known
    function stepsOf(field) {
        const had = field?.steps ?? [], names = known.find(k => k.name === of?.name && k.node === field?.id)?.steps ?? []
        // One machine may go through several lists and only tells of the one it is in
        const same = had.every((s, i) => names[i] === s.title)
        const all = same && names.length > 0 ? Math.max(had.length, names.length) : Math.max(field?.of ?? 0, had.length), out = had.slice()
        for (let i = had.length; i < all; i++) out.push({ title: names[i] ?? "", state: "" })
        return out
    }
    /// Seconds until it ends, as long as everything takes what it took the last time
    readonly property real togo: {
        let one = 0, beside = 0
        for (const f of of?.fields ?? []) {
            const left = f.state === "ok" || f.state === "failed" ? 0 : Math.max(0, f.takes - spent(f))
            if (f.group === "quick") one += left; else if (f.group === "machine") beside = Math.max(beside, left)
        }
        return runs ? one + beside : 0
    }
    function start() { request({ do: "start", name: of.name, kind: kind }) }
    function stop() { request({ do: "stop", run: of.id }) }

    // ------------------------------------------------------------ what waits, the sessions, the usage
    property var cards: []
    readonly property var open: cards.filter(c => !c.answer)
    property string card: ""
    readonly property var asked: cards.find(c => c.id === card) ?? null
    /// The newest one. While cards are read nothing chooses but the person: whatever comes in or goes meanwhile, a yes never
    /// lands on another card than the one that stood there
    function choose() { card = (open[0] ?? cards[0])?.id ?? "" }

    property var sessions: []
    property string session: ""
    readonly property var talked: sessions.find(s => s.id === session) ?? sessions[0] ?? null

    property var usage: null
}
