// What the field offers while one types: the staff after @, the commands after / at the start. And
// whom a message goes to. Tested by tests/chat.js.
.pragma library

/// What is being typed at the cursor: { kind: "name" | "command", word, from, to }, or null
function typing(text, cursor) {
    const before = String(text).slice(0, cursor)
    const command = before.match(/^\/([\w-]*)$/)
    if (command) return { kind: "command", word: command[1].toLowerCase(), from: 0, to: cursor }
    const name = before.match(/(^|[\s(,;])@([\w-]*)$/)
    return name ? { kind: "name", word: name[2].toLowerCase(), from: cursor - name[2].length - 1, to: cursor } : null
}
/// How each of the staff is called with an @: the first word of the name
function handle(name) { return String(name).split(" ")[0] }
/// What fits: those that begin so, then those that hold it. `things` have a `word` and a `text`
function fitting(word, things) {
    const w = String(word).toLowerCase(), key = t => String(t.word).toLowerCase()
    const begins = things.filter(t => key(t).startsWith(w))
    return begins.concat(things.filter(t => begins.indexOf(t) < 0 && w !== "" && (key(t).indexOf(w) >= 0 || String(t.text || "").toLowerCase().indexOf(w) >= 0)))
}
/// The text with the choice in place of what was typed, and where the cursor then stands
function taken(text, hit, word) {
    const put = (hit.kind === "command" ? "/" : "@") + word + " "
    const rest = String(text).slice(hit.to).replace(/^ /, "")
    return { text: String(text).slice(0, hit.from) + put + rest, cursor: hit.from + put.length }
}
/// Whom a message names, in that order, of [{ id, word }]; nobody named: everyone
function named(text, staff) {
    const out = []
    for (const m of String(text).matchAll(/(^|[\s(,;])@([\w-]+)/g)) {
        const one = staff.find(s => s.word.toLowerCase() === m[2].toLowerCase() || s.id === m[2].toLowerCase())
        if (one && out.indexOf(one.id) < 0) out.push(one.id)
    }
    return out.length > 0 ? out : staff.map(s => s.id)
}

if (typeof module !== "undefined") module.exports = { typing, handle, fitting, taken, named }
