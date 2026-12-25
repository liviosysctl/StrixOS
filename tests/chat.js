// What the chat does without its window (shell/qml/chat/Chat*.js): its lists, times and costs, the
// pieces of an answer and the passages in it, what the field offers, what changed in a file.
//   node chat.js ../shell/qml/chat ../shell/qml/StrixAppMarkdown.js
const fs = require("fs"), path = require("path"), os = require("os")
const room = fs.mkdtempSync(path.join(os.tmpdir(), "strix-chat-"))
const load = file => {
    const to = path.join(room, path.basename(file))
    fs.writeFileSync(to, fs.readFileSync(file, "utf8").replace(/^\.pragma library$/m, ""))
    return require(to)
}
const [lists, reading, complete, diff] = ["Lists", "Reading", "Complete", "Changes"].map(n => load(path.join(process.argv[2], "Chat" + n + ".js")))
const md = load(process.argv[3])
let passed = 0, failed = 0
function is(what, got, want) {
    const a = JSON.stringify(got), b = JSON.stringify(want)
    if (a === b) passed++; else { failed++; console.log("FAIL " + what + "\n  got  " + a + "\n  want " + b) }
}
const ids = l => l.map(t => t.id)

// ------------------------------------------------------------------ lists
is("a new thing goes to the end", ids(lists.put([{ id: 1 }], { id: 2 })), [1, 2])
is("a known one is changed in its place", lists.put([{ id: 1, a: 1, b: 1 }, { id: 2 }], { id: 1, a: 2 }), [{ id: 1, a: 2, b: 1 }, { id: 2 }])
is("pinned first, then the last written", ids(lists.ordered([{ id: "a", updated_at: "2026-12-24T10:00:00Z" }, { id: "b", updated_at: "2026-12-25T10:00:00Z" }, { id: "c", pinned: true, updated_at: "2026-12-01T10:00:00Z" }])), ["c", "b", "a"])
is("a question on the side stands under its talk", ids(lists.nested([{ id: "a", updated_at: "1" }, { id: "s", updated_at: "3", parent: { talk: "a" } }, { id: "b", updated_at: "2" }])), ["b", "a", "s"])
is("without its talk it stands by itself", ids(lists.nested([{ id: "s", updated_at: "3", parent: { talk: "gone" } }])), ["s"])

const steps = lists.logged([], [{ n: 1, ok: true }, { n: 2, ok: null }])
is("a step that still runs is asked for again", [lists.finished([]), lists.finished(steps), lists.finished(lists.logged(steps, [{ n: 2, ok: false }, { n: 3, ok: true }]))], [0, 1, 3])
is("the steps stand with the newest first, each once", lists.logged(steps, [{ n: 2, ok: false }, { n: 3, ok: true }]).map(s => [s.n, s.ok]), [[3, true], [2, false], [1, true]])
is("a mark takes whole names", [reading.words("On DEG-HV-02 nothing", 7, 14), reading.words("See backup-plan.md.", 4, 6), reading.words("So - no", 0, 1), reading.words("Yes. No", 0, 2)], [[3, 20], [4, 18], [0, 2], [0, 3]])
is("a mark takes whole words", [reading.words("Nothing exists twice.", 9, 17), reading.words("Größe ändern", 1, 3), reading.words("a, b", 1, 2)], [[8, 20], [0, 5], [1, 2]])

// A ListModel, as far as it is used
function rows(keys) {
    const l = keys.map(k => ({ key: k })), moves = []
    return { get count() { return l.length }, get: i => l[i], moves: moves, remove: i => { moves.push("-"); l.splice(i, 1) }, insert: (i, r) => { moves.push("+"); l.splice(i, 0, r) }, move: (a, b) => { moves.push("m"); l.splice(b, 0, l.splice(a, 1)[0]) }, keys: () => l.map(r => r.key).join("") }
}
const synced = (from, to) => { const m = rows(from.split("")); lists.sync(m, to.split("")); return [m.keys(), m.moves.join("")] }
is("a list follows with the least that moves", [synced("abc", "abc"), synced("abc", "cab"), synced("abc", "ac"), synced("ac", "abc"), synced("", "ab"), synced("abc", "")],
    [["abc", ""], ["cab", "m"], ["ac", "-"], ["abc", "+"], ["ab", "++"], ["", "---"]])

const now = new Date(2026, 11, 25, 16, 30)
const at = (...d) => new Date(...d).toISOString()
is("times", [at(2026, 11, 25, 16, 29, 40), at(2026, 11, 25, 9, 14), at(2026, 11, 24, 23, 59), at(2026, 11, 18, 9, 0), at(2025, 11, 18, 9, 0), "", "nonsense"].map(t => lists.when(t, now)),
    ["now", "09:14", "Thu", "18 Dec", "18 Dec 2025", "", ""])
is("a time looked at closer", lists.moment(at(2026, 11, 24, 9, 5), now), "Thu, 09:05")
is("costs", [0, 1.8, 7.049, "x"].map(lists.francs), ["Fr. 0.00", "Fr. 1.80", "Fr. 7.05", "Fr. 0.00"])
is("durations", [0, 420, 2100, 59600, 125000, 120000].map(lists.took), ["", "0.4 s", "2 s", "1 min", "2 min 5 s", "2 min"])
is("sizes", [12, 14200, 2400000, 18000000].map(lists.size), ["12 B", "14 kB", "2.4 MB", "18 MB"])
is("names in a sentence", [[], ["A"], ["A", "B"], ["A", "B", "C"]].map(lists.listed), ["", "A", "A and B", "A, B and C"])
is("the work in one line", [lists.work([{ took: 900 }], 2000), lists.work([{ took: 1000 }, { took: 2000 }]), lists.work([{}])], ["1 step in 2 s", "2 steps in 3 s", "1 step"])
is("schedules read", ["daily 07:30", "weekdays 07:30", "mon 08:00", "monthly 1 08:00", "once 2026-12-31T18:00:00+01:00", "hourly"].map(lists.spoken),
    ["Every day at 07:30", "Weekdays at 07:30", "Every Monday at 08:00", "On day 1 of the month at 08:00", "31 Dec at 18:00", "hourly"])
is("schedules written", [{ every: "daily", at: "7:30" }, { every: "monthly", at: "08:00", on: "31" }, { every: "once", at: "1800", on: "2026-12-31" }, { every: "daily", at: "25:00" }, { every: "monthly", at: "08:00", on: "40" }, { every: "once", at: "08:00", on: "" }].map(lists.scheduled),
    ["daily 07:30", "monthly 31 08:00", "once 2026-12-31T18:00:00", "", "", ""])
is("days as one types them", ["today", "tomorrow", "sun", "friday", "24.12.", "31.12", "2027-01-05", "31.2.", "soon"].map(w => lists.dated(w, now)),
    ["2026-12-25", "2026-12-26", "2026-12-27", "2027-01-01", "2027-12-24", "2026-12-31", "2027-01-05", "", ""])
is("what was found begins just before the word", [
    lists.excerpt("The job **nightly-copy** writes to the second disk, and the backup of the lab waits for it", "backup"),
    lists.excerpt("The backup ran", "BACKUP"), lists.excerpt("A long line in which the last disk is named", "disk nothere"),
    lists.excerpt("Averyveryverylongwordwithoutablank backup", "blank"), lists.excerpt("Only the title has it", "else"), lists.excerpt(undefined, "x")],
    ["…and the backup of the lab waits for it", "The backup ran", "…the last disk is named", "…rdwithoutablank backup", "Only the title has it", ""])
is("what an answer comes to", [lists.gist("## Plan\n\nMore"), lists.gist("**Done.** The logs stop."), lists.gist("- Call the bank tomorrow"), lists.gist("```\ncode\n```\nAfter it"), lists.gist("")], ["Plan", "Done", "Call the bank tomorrow", "After it", ""])

// ------------------------------------------------------------------ reading
const cut = s => reading.pieces(md.blocks(s))
is("a list is one piece an item", cut("Before\n\n- one\n- two\n  more\n\nafter").map(p => [p.type, p.mark || "", p.text]), [["text", "", "Before"], ["item", "•", "one"], ["item", "•", "two\nmore"], ["text", "", "after"]])
is("numbers go on, from where they begin", cut("3. a\n1. b\n1. c").map(p => p.mark), ["3.", "4.", "5."])
is("a list in a list", cut("- a\n  1. b\n  2. c\n- d").map(p => [p.depth, p.mark]), [[0, "•"], [1, "1."], [1, "2."], [0, "•"]])
is("boxes", cut("- [ ] a\n- [x] b").map(p => [p.done, p.text]), [[false, "a"], [true, "b"]])
const before = cut("One\n\nTwo"), after = cut("One\n\nTwo and mo")
const both = reading.kept(before, after)
is("what stands stays the same thing", [both[0] === before[0], both[1] === before[1], both[1].text], [true, false, "Two and mo"])

const page = ["Nothing exists twice.", "the logs of  DEG-LOG-01 and the logs of others", "about two\u2028hours"]
is("a passage", reading.locate(page, "logs of DEG-LOG-01"), [{ piece: 1, from: 4, to: 23 }])
is("the second of the same", reading.locate(page, "the logs of", 1), [{ piece: 1, from: 28, to: 39 }])
is("a later one that is gone is the first", reading.locate(page, "the logs of", 5), [{ piece: 1, from: 0, to: 11 }])
is("over two pieces", reading.locate(page, "exists twice.\nthe logs"), [{ piece: 0, from: 8, to: 21 }, { piece: 1, from: 0, to: 8 }])
is("a break of a line is a blank", reading.locate(page, "two hours"), [{ piece: 2, from: 6, to: 15 }])
is("what is not there", [reading.locate(page, "nowhere"), reading.locate(page, "  ")], [[], []])
is("which one it is", [reading.which(page, "the logs of", 1, 0), reading.which(page, "the logs of", 1, 28), reading.which(page, "about two", 2, 0)], [0, 1, 0])

// ------------------------------------------------------------------ the field
is("a name being typed", complete.typing("Hello @wh", 9), { kind: "name", word: "wh", from: 6, to: 9 })
is("a mail address is no name", complete.typing("a@b", 3), null)
is("a command only at the start", [complete.typing("/pl", 3), complete.typing("and /pl", 7)], [{ kind: "command", word: "pl", from: 0, to: 3 }, null])
const staff = [{ id: "glados", word: "GLaDOS" }, { id: "anger", word: "Anger" }, { id: "pbody", word: "P-body" }]
is("what fits, the beginning first", complete.fitting("a", staff).map(s => s.id), ["anger", "glados"])
is("nothing typed yet: all", complete.fitting("", staff).length, 3)
is("the choice in its place", complete.taken("Hello @wh there", { kind: "name", from: 6, to: 9 }, "Wheatley"), { text: "Hello @Wheatley there", cursor: 16 })
is("whom it goes to", [complete.named("@anger and @P-body, please", staff), complete.named("everyone", staff)], [["anger", "pbody"], ["glados", "anger", "pbody"]])

// ------------------------------------------------------------------ changes
is("a line exchanged", diff.changes("a\nb\nc", "a\nx\nc"), [{ kind: "same", text: "a" }, { kind: "gone", text: "b" }, { kind: "new", text: "x" }, { kind: "same", text: "c" }])
is("far from the change nothing is shown", diff.changes("1\n2\n3\n4\n5\n6", "1\n2\n3\n4\n5\n7", 1).map(l => l.kind), ["cut", "same", "gone", "new"])
is("the same is no change", diff.changes("a\nb", "a\nb").map(l => l.kind), ["cut"])
is("lines that moved in between stay", diff.changes("a\nb\nc\nd", "b\nc\nx\nd").map(l => l.kind[0] + l.text), ["ga", "sb", "sc", "nx", "sd"])

console.log(passed + " passed, " + failed + " failed")
process.exit(failed > 0 ? 1 : 0)
