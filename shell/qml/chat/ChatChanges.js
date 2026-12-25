// What changed from one version of a text to the next, by lines, with a little of what stands around
// it. Tested by tests/chat.js.
.pragma library

/// [{ kind: "same" | "gone" | "new" | "cut", text }]; "cut" stands for the lines left out between
function changes(before, after, around) {
    const a = String(before).split("\n"), b = String(after).split("\n")
    let head = 0, tail = 0
    while (head < a.length && head < b.length && a[head] === b[head]) head++
    while (tail < a.length - head && tail < b.length - head && a[a.length - 1 - tail] === b[b.length - 1 - tail]) tail++
    const all = a.slice(0, head).map(t => ({ kind: "same", text: t }))
        .concat(middle(a.slice(head, a.length - tail), b.slice(head, b.length - tail)))
        .concat(a.slice(a.length - tail).map(t => ({ kind: "same", text: t })))
    return folded(all, around === undefined ? 2 : around)
}
/// The longest common lines of two pieces; two that are too long for that are simply exchanged
function middle(a, b) {
    const gone = t => ({ kind: "gone", text: t }), fresh = t => ({ kind: "new", text: t })
    if (a.length * b.length > 4000000) return a.map(gone).concat(b.map(fresh))
    const w = b.length + 1, best = new Uint32Array((a.length + 1) * w)
    for (let i = a.length - 1; i >= 0; i--)
        for (let j = b.length - 1; j >= 0; j--)
            best[i * w + j] = a[i] === b[j] ? best[(i + 1) * w + j + 1] + 1 : Math.max(best[(i + 1) * w + j], best[i * w + j + 1])
    const out = []
    let i = 0, j = 0
    while (i < a.length && j < b.length) {
        if (a[i] === b[j]) { out.push({ kind: "same", text: a[i] }); i++; j++ }
        else if (best[(i + 1) * w + j] >= best[i * w + j + 1]) out.push(gone(a[i++]))
        else out.push(fresh(b[j++]))
    }
    return out.concat(a.slice(i).map(gone), b.slice(j).map(fresh))
}
function folded(lines, around) {
    const near = lines.map(() => false)
    lines.forEach((l, i) => { if (l.kind !== "same") for (let k = Math.max(0, i - around); k <= Math.min(lines.length - 1, i + around); k++) near[k] = true })
    const out = []
    lines.forEach((l, i) => { if (near[i]) out.push(l); else if (out.length === 0 || out[out.length - 1].kind !== "cut") out.push({ kind: "cut", text: "" }) })
    return out
}

if (typeof module !== "undefined") module.exports = { changes }
