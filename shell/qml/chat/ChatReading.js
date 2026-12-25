// What is read in the chat, cut into the pieces it is drawn in, and where a passage stands in them.
// A piece is a paragraph, one item of a list, a heading, a quote, code, a table: each has words of its
// own, so that every line stands as far from the next one wherever it is. Tested by tests/chat.js.
.pragma library

/// The items of a list as pieces: { type: "item", depth, mark, text }
function items(text) {
    const out = [], stack = []
    for (const line of String(text).split("\n")) {
        const m = line.match(/^(\s*)([-*+]|\d{1,3}[.)])\s+(.*)$/)
        if (!m) {
            const last = out[out.length - 1]
            if (last && line.trim() !== "") last.text += "\n" + line.trim()
            continue
        }
        const at = m[1].length
        while (stack.length > 1 && at < stack[stack.length - 1].at) stack.pop()
        if (stack.length === 0 || at > stack[stack.length - 1].at + 1) stack.push({ at: at, next: parseInt(m[2]) || 1 })
        const level = stack[stack.length - 1], box = m[3].match(/^\[([ xX])\]\s+(.*)$/)
        out.push({ type: "item", depth: stack.length - 1, mark: /\d/.test(m[2]) ? level.next++ + "." : "•", done: box ? box[1] !== " " : null, text: box ? box[2] : m[3] })
    }
    return out
}
/// The blocks of StrixAppMarkdown.js as pieces
function pieces(blocks) {
    const out = []
    for (const b of blocks) {
        if (b.type !== "list") { out.push(b); continue }
        const list = items(b.text)
        list.forEach((i, n) => { i.first = n === 0; out.push(i) })
    }
    return out
}
/// The new pieces with the old ones where nothing changed: what stands stays as it is drawn while
/// the end of an answer is still being written
function kept(before, after) {
    return after.map((piece, i) => i < before.length && JSON.stringify(before[i]) === JSON.stringify(piece) ? before[i] : piece)
}

// ------------------------------------------------------------------ passages
/// A text with every run of blanks as one, and for each of its letters where it stood
function flat(text) {
    let out = "", blank = true
    const at = []
    for (let i = 0; i < text.length; i++) {
        const c = text[i]
        if (/[\s\u00a0\u2028\u2029]/.test(c)) {
            if (!blank) { out += " "; at.push(i) }
            blank = true
        } else { out += c; at.push(i); blank = false }
    }
    return { text: out, at: at }
}
/// Every place a passage stands at, each as [{ piece, from, to }]: the pieces and the letters in them.
/// `texts` are the words of the pieces as they are read
function places(texts, quote) {
    const letters = [], owner = []
    texts.forEach((t, piece) => {
        const f = flat(String(t) + "\n")
        for (let i = 0; i < f.text.length; i++) { letters.push(f.text[i]); owner.push([piece, f.at[i]]) }
    })
    const page = letters.join(""), wanted = flat(String(quote)).text.trim(), out = []
    if (wanted === "") return out
    for (let start = page.indexOf(wanted); start >= 0; start = page.indexOf(wanted, start + 1)) {
        const spans = []
        for (let i = start; i < start + wanted.length; i++) {
            if (page[i] === " ") continue
            const last = spans[spans.length - 1]
            if (last && last.piece === owner[i][0]) last.to = owner[i][1] + 1
            else spans.push({ piece: owner[i][0], from: owner[i][1], to: owner[i][1] + 1 })
        }
        out.push(spans)
    }
    return out
}
/// The `nth` of them; the first when there are not as many any more, [] when it is gone
function locate(texts, quote, nth) {
    const all = places(texts, quote)
    return all[nth || 0] || all[0] || []
}
/// Which of the same passages the one is that begins there
function which(texts, quote, piece, from) {
    const n = places(texts, quote).findIndex(p => p[0].piece > piece || p[0].piece === piece && p[0].from >= from)
    return Math.max(0, n)
}

/// How high a message will be, before it was ever drawn: from its letters, to be right by about a line
function guess(text, width) {
    const row = Math.max(20, width / 7.1)
    let lines = 0
    for (const l of String(text).split("\n")) lines += l.trim() === "" ? 0.55 : Math.ceil(l.length / row)
    return Math.round(lines * 22 + 8)
}

/// Widens what was marked to whole words: nobody means half of one. A sign between two letters belongs
/// to the word: DEG-HV-02, backup-plan.md, 3.5, don't
function words(text, from, to) {
    const plain = i => i >= 0 && i < text.length && /[A-Za-z0-9_\u00c0-\u024f]/.test(text[i])
    const letter = i => plain(i) || i > 0 && /[-.\/@:'\u2019]/.test(text[i]) && plain(i - 1) && plain(i + 1)
    while (from < to && letter(from) && letter(from - 1)) from--
    while (to > from && letter(to - 1) && letter(to)) to++
    return [from, to]
}

if (typeof module !== "undefined") module.exports = { items, pieces, kept, places, locate, which, guess, words }
