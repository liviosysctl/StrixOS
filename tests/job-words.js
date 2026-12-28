// What the shell says about the jobs of the machine (shell/qml/JobWords.js), checked against states as
// packages/tools writes them. node job-words.js JobWords.js
const fs = require("fs"), path = require("path"), os = require("os"), assert = require("assert")
const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "job-words-")), "words.js")
fs.writeFileSync(file, fs.readFileSync(process.argv[2], "utf8").replace(/^\.pragma library$/m, ""))
const words = require(file)

const job = (more) => Object.assign({
    run: "r", kind: "update", subject: "", started: 100, ended: 0, from: "a", to: "b", restart: [], end: null,
    steps: [{ step: "fetch", state: "done" }, { step: "build", state: "now" }, { step: "switch", state: "ahead" }],
    progress: { built: 1, builds: 4, fetched: 2, fetches: 8, bytes: 5e8, total_bytes: 1e9, running: [] }
}, more)
const over = (code, more) => job(Object.assign({ end: { code: code, message: "Why." } }, more))

// The whole way: what is not needed is no step, a step without a known share has just begun
const way = (steps, more) => words.course(job(Object.assign({ steps: steps }, more)))
const three = [{ step: "look", state: "done" }, { step: "build", state: "now", title: "Download and build" }, { step: "switch", state: "ahead" }]
assert.deepEqual(way(three), { names: ["Look up", "Build", "Switch"], share: 1.375 / 3, title: "Download and build", word: "Step 2 of 3", status: "running" })
assert.equal(way(three, { progress: {} }).share, 1.02 / 3)
assert.deepEqual(way([{ step: "themes", state: "skipped" }].concat(three)).names, ["Look up", "Build", "Switch"])
const stuck = three.map(s => s.state === "now" ? Object.assign({}, s, { state: "failed" }) : s)
assert.equal(way(stuck, { end: { code: 1, message: "Why." } }).word, "Failed at step 2")
assert.equal(way(stuck, { end: { code: 1, message: "Why." } }).status, "failed")
assert.equal(way(stuck, { end: { code: 130, message: "" } }).word, "Stopped at step 2")
assert.equal(way(stuck, { end: { code: 130, message: "" } }).status, "running", "stopped by hand is not wrong")
assert.equal(way(three.map(s => ({ step: s.step, state: "done" })), { end: { code: 0, message: "" } }).status, "passed")
assert.deepEqual(words.course(null), { names: [], share: 0, title: "", word: "", status: "running" })

// Half of the download and a quarter of the builds; nothing known yet; nothing to download
assert.equal(words.share(job()), 0.375)
assert.equal(words.share(job({ progress: {} })), -1)
assert.equal(words.share(null), -1)
assert.equal(words.share(job({ progress: { built: 1, builds: 2, fetched: 0, fetches: 0, bytes: 0, total_bytes: 0 } })), 0.5)

assert.equal(words.farewell(job(), ""), null, "it still runs")
assert.equal(words.farewell(over(130), ""), null, "stopped by hand")
assert.equal(words.farewell(over(0), "").title, "Strix is updated")
assert.equal(words.farewell(over(0, { to: "a" }), "").title, "Strix is up to date")
assert.match(words.farewell(over(0, { restart: ["The kernel is new."] }), "").text, /Restart/)
assert.deepEqual(words.farewell(over(3), ""), { title: "The update did not work", text: "Why." })
assert.ok(words.farewell(over(7), "").urgent)
assert.equal(words.farewell(over(0, { kind: "back", subject: "43" }), "").title, "Version 43 runs")
assert.equal(words.farewell(over(0, { kind: "install" }), "Krita").title, "Krita is installed")
assert.deepEqual(words.farewell(over(3, { kind: "remove" }), "Krita"), { title: "Krita was not removed", text: "Why." })
console.log("the words of the jobs are right")
