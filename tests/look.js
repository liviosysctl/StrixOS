// The look of Strix, as far as a program can judge it: reads every surface of the shell, the greeter
// and the installer, and names what .unslop-anything/chart.md rules out (look/rules.js).
//   node tests/look.js [ROOT]            fails at a finding that is new, or a baseline that is too long
//   node tests/look.js [ROOT] --list     everything that stands today, the baseline included
//   node tests/look.js [ROOT] --shorten  takes out of the baseline what is gone; it never adds
//
// look-baseline.txt holds what stood when the check came: it may only get shorter. What is meant to
// be as it is says so beside its line, or in the line above, with the reason:
//   // look: gradient because the end of a list fades where it goes on
const fs = require("fs"), path = require("path")
const { read, tokens } = require("./look/qml.js")
const { rules, said, inWords, inObjects, nameless, echoes } = require("./look/rules.js")
const { stacked } = require("./look/plates.js")

// Aperture has a look of its own, the one of the slides of Portal 2, and is no surface of Strix. Only that
// it stands still where one wants less motion (`flicker`) is asked of it as well
const aperture = /(^|\/)(Ap[A-Z][^/]*|Aperture|GladosCursor|Staff[^/]*)\.(qml|js)$|\/(mount|eye)\//
const folders = ["shell/qml", "shell/greeter", "installer/gui/qml"]
const texts = ["shell/settings.toml", "shell/menu.toml", "installer/gui/texts.json"]

function* below(dir) {
    for (const e of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name < b.name ? -1 : 1)) {
        const p = path.join(dir, e.name)
        if (e.isDirectory()) yield* below(p)
        else if (/\.(qml|js)$/.test(e.name)) yield p
    }
}

/// { line: Map(rule → { reason, used }) } of what is meant to be as it is
function meant(words) {
    const by = new Map()
    for (const [i, t] of words.entries()) {
        const m = t.kind === "comment" && /\blook: ([a-z]+(?:, [a-z]+)*) because (.+)/.exec(t.text)
        if (!m) continue
        const alone = !words[i - 1] || words[i - 1].line < t.line
        for (const rule of m[1].split(", ")) by.set((alone ? t.line + 1 : t.line) + " " + rule, { rule, line: t.line, reason: m[2].trim(), used: false })
    }
    return by
}

/// Findings in the words of a table of texts: name = "…" in TOML, "name": "…" in JSON
function* inTexts(text, file) {
    const lines = text.split("\n")
    let entry = {}
    for (const [i, line] of lines.entries()) {
        if (/^\s*(\[|$)/.test(line)) entry = {}
        const m = /^\s*"?([\w-]+)"?\s*[=:]\s*"((?:[^"\\]|\\.)*)"/.exec(line)
        if (!m || /^(id|icon|page|run|open|command|keys?|do|then|kind|group)$/.test(m[1])) continue
        for (const rule of said(m[2])) yield { rule, line: i + 1, about: m[2] }
        if (/\.toml$/.test(file)) {
            if (/^(title|name)$/.test(m[1])) entry.title = m[2]
            else if (/^(text|about|detail|summary)$/.test(m[1]) && entry.title && echoes(entry.title, m[2])) yield { rule: "echo", line: i + 1, about: entry.title + " / " + m[2] }
        }
    }
}

/// files: [{ path, text }] → [{ file, line, rule, about }], in the order of the files
function judge(files) {
    const found = [], qml = [], reasons = new Map()
    for (const f of files) {
        if (!/\.(qml|js)$/.test(f.path)) { for (const x of inTexts(f.text, f.path)) found.push({ file: f.path, ...x }); continue }
        let words = null
        try {
            if (/\.js$/.test(f.path)) words = tokens(f.text)
            else {
                const r = read(f.text)
                words = r.words
                qml.push({ name: path.basename(f.path, ".qml"), path: f.path, tree: r.tree })
                if (aperture.test(f.path)) { qml.pop(); for (const x of inObjects(r.tree)) if (x.rule === "flicker") found.push({ file: f.path, ...x }); reasons.set(f.path, new Map()); continue }
                for (const x of inObjects(r.tree)) found.push({ file: f.path, ...x })
            }
        } catch (e) { found.push({ file: f.path, line: 1, rule: "unreadable", about: e.message }); continue }
        reasons.set(f.path, meant(words))
        for (const x of inWords(words)) found.push({ file: f.path, ...x })
    }
    found.push(...nameless(qml))
    for (const x of stacked(qml)) found.push({ file: x.file.path, line: x.line, rule: x.rule, about: x.about })
    const left = found.filter(x => {
        const m = (reasons.get(x.file) || new Map()).get(x.line + " " + x.rule)
        if (m) m.used = true
        return !m
    })
    // An exception that excuses nothing any more is taken away with what it excused
    for (const [file, by] of reasons) for (const m of by.values()) {
        if (!rules[m.rule]) left.push({ file, line: m.line, rule: "exception", about: m.rule + " is no rule" })
        else if (!m.used) left.push({ file, line: m.line, rule: "exception", about: m.rule + " is not broken here" })
        else if (m.reason.split(/\s+/).length < 4) left.push({ file, line: m.line, rule: "exception", about: m.rule + " without a reason" })
    }
    const order = new Map(files.map((f, i) => [f.path, i]))
    return left.sort((a, b) => order.get(a.file) - order.get(b.file) || a.line - b.line || (a.rule < b.rule ? -1 : 1))
}

const entry = x => [x.rule, x.file, x.about.replace(/\s+/g, " ").trim().slice(0, 100)].join("  ")

/// What is new against the baseline, and what of the baseline is gone
function compare(found, baseline) {
    const left = new Map()
    for (const l of baseline) left.set(l, (left.get(l) || 0) + 1)
    const fresh = found.filter(x => { const e = entry(x), n = left.get(e) || 0; if (n > 0) left.set(e, n - 1); return n === 0 })
    return { fresh, gone: [...left].flatMap(([l, n]) => Array(n).fill(l)) }
}

function files(root) {
    const all = folders.flatMap(d => [...below(path.join(root, d))]).concat(texts.map(t => path.join(root, t)))
    return all.map(p => ({ path: path.relative(root, p), text: "" })).filter(f => !aperture.test(f.path) || /\.qml$/.test(f.path)).map(f => ({ path: f.path, text: fs.readFileSync(path.join(root, f.path), "utf8") }))
}

function main(args) {
    const root = args.find(a => !a.startsWith("--")) || path.join(__dirname, ".."), list = path.join(root, "tests/look-baseline.txt")
    const found = judge(files(root)), says = x => rules[x.rule] || "The check has to understand it."
    const all = fs.existsSync(list) ? fs.readFileSync(list, "utf8").split("\n") : []
    const head = all.filter(l => l.startsWith("#")), baseline = all.filter(l => l !== "" && !l.startsWith("#"))
    if (args.includes("--list")) {
        for (const x of found) console.log(x.file + ":" + x.line + "  " + x.rule + "  " + x.about)
        const by = {}
        for (const x of found) by[x.rule] = (by[x.rule] || 0) + 1
        console.log(found.length + " findings: " + Object.entries(by).map(([r, n]) => r + " " + n).join(", "))
        return 0
    }
    const { fresh, gone } = compare(found, baseline)
    if (args.includes("--shorten")) {
        const out = new Map()
        for (const l of gone) out.set(l, (out.get(l) || 0) + 1)
        const kept = baseline.filter(l => { const n = out.get(l) || 0; if (n > 0) out.set(l, n - 1); return n === 0 })
        fs.writeFileSync(list, head.concat(kept).join("\n") + "\n")
        console.log(gone.length + " lines taken out, " + kept.length + " stand")
        return 0
    }
    for (const x of fresh) console.log(x.file + ":" + x.line + "  " + x.about + "\n    " + x.rule + ": " + says(x))
    for (const l of gone) console.log("gone, and still in tests/look-baseline.txt: " + l)
    if (gone.length > 0) console.log("    Take it out: node tests/look.js --shorten")
    console.log(fresh.length + " new, " + (baseline.length - gone.length) + " from before")
    return fresh.length > 0 || gone.length > 0 ? 1 : 0
}

module.exports = { judge, compare, entry, files }
if (require.main === module) process.exit(main(process.argv.slice(2)))
