// Markdown in blocks, for the pages of the docs, notes and tickets of the Strix app
// (StrixAppText). What stands inside a line is left to Qt (Text.MarkdownText); the blocks are split
// here, so that a table is a table, code can be copied, and a long page is only made where one
// reads it. Tested by tests/strix-app.js.
.pragma library

// Keys of the things in the app: TODO-12, NOTE-5, TKT-7
var KEY = /(^|[\s(,;:"'“])((?:TODO|NOTE|EVT|PRJ|TKT|INC|AST)-\d+)(?![\w-])/g

/// The words of a line without its marks, for the outline and as the name of an anchor
function plain(text) {
    return String(text).replace(/!\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/\[([^\]]*)\]\([^)]*\)/g, "$1")
        .replace(/[*_`~]+/g, "").replace(/\s+/g, " ").trim()
}
/// The anchor a heading has on Forgejo and GitHub: "Order and open points" is order-and-open-points
function anchor(text) {
    return plain(text).toLowerCase().replace(/[^\w\u00c0-\u024f\s-]/g, "").trim().replace(/\s/g, "-")
}

function cells(line) {
    // A bar in code or behind a backslash is no edge of a cell
    const out = []
    let cell = "", code = false
    const body = line.trim().replace(/^\|/, "").replace(/\|$/, "")
    for (let i = 0; i < body.length; i++) {
        const c = body[i]
        if (c === "\\" && body[i + 1] === "|") { cell += "|"; i++; continue }
        if (c === "`") code = !code
        if (c === "|" && !code) { out.push(cell.trim()); cell = ""; continue }
        cell += c
    }
    out.push(cell.trim())
    return out
}
const isRule = l => /^\s{0,3}([-*_])(\s*\1){2,}\s*$/.test(l)
const isFence = l => l.match(/^\s{0,3}(`{3,}|~{3,})\s*([^`\s]*)/)
const isHeading = l => l.match(/^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/)
const isItem = l => /^\s*([-*+]|\d{1,3}[.)])\s+/.test(l)
const isQuote = l => /^\s{0,3}>/.test(l)
const isDivider = l => /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/.test(l) && l.indexOf("|") >= 0

/// The blocks of a page: { type: "heading", level, text, anchor } | "text" | "list" | "quote"
/// { text } | "code" { lang, text } (`inset`: it belongs to the item of the list over it) | "table" { head, rows, numeric } | "image" { alt, src } | "rule"
function blocks(source) {
    const lines = String(source || "").replace(/\r\n?/g, "\n").replace(/\t/g, "    ").split("\n")
    const out = [], seen = {}
    let i = 0
    // What a page says about itself between two lines of dashes at its top is not for reading
    if (lines[0] === "---") {
        const end = lines.indexOf("---", 1)
        if (end > 0) i = end + 1
    }
    const starts = l => l.trim() === "" || isFence(l) || isHeading(l) || isRule(l) || isQuote(l) || isItem(l)
    while (i < lines.length) {
        const line = lines[i]
        if (line.trim() === "") { i++; continue }
        const fence = isFence(line)
        if (fence) {
            const body = [], indent = line.match(/^\s*/)[0].length
            i++
            while (i < lines.length && !(lines[i].trim().startsWith(fence[1]) && /^[`~]+$/.test(lines[i].trim()))) {
                body.push(lines[i].slice(Math.min(indent, lines[i].match(/^\s*/)[0].length)))
                i++
            }
            i++
            out.push({ type: "code", lang: fence[2], text: body.join("\n") })
            continue
        }
        // Four spaces in: code without a fence. It goes on over blank lines while the next is in too
        if (/^ {4}/.test(line)) {
            const body = []
            while (i < lines.length && (/^ {4}/.test(lines[i]) || lines[i].trim() === "")) { body.push(lines[i].slice(4)); i++ }
            out.push({ type: "code", lang: "", text: body.join("\n").replace(/\s+$/, "") })
            continue
        }
        const heading = isHeading(line)
        if (heading) {
            // The same heading twice on a page: the second is name-1, as on Forgejo
            let name = anchor(heading[2])
            const n = seen[name] = (seen[name] === undefined ? -1 : seen[name]) + 1
            if (n > 0) name += "-" + n
            out.push({ type: "heading", level: heading[1].length, text: heading[2], anchor: name })
            i++
            continue
        }
        if (isRule(line)) { out.push({ type: "rule" }); i++; continue }
        if (line.indexOf("|") >= 0 && i + 1 < lines.length && isDivider(lines[i + 1])) {
            const head = cells(line), rows = []
            i += 2
            while (i < lines.length && lines[i].trim() !== "" && lines[i].indexOf("|") >= 0) {
                const row = cells(lines[i])
                while (row.length < head.length) row.push("")
                rows.push(row.slice(0, head.length))
                i++
            }
            const numeric = head.map((_, c) => rows.length > 0 && rows.every(r => /^((CHF|Fr\.|EUR|USD|[€$£])\s?)?[-+]?[\d.,']+\s?(%|[KMGT]i?B|[KMGT]bit\/s|ms|s|min|h|W|°C|CHF|EUR|USD|[€$£])?$/.test(plain(r[c])) || plain(r[c]) === ""))
            out.push({ type: "table", head: head, rows: rows, numeric: numeric })
            continue
        }
        const image = line.trim().match(/^!\[([^\]]*)\]\(([^)\s]+)[^)]*\)$/)
        if (image) { out.push({ type: "image", alt: image[1], src: image[2] }); i++; continue }
        if (isQuote(line)) {
            const body = []
            while (i < lines.length && (isQuote(lines[i]) || lines[i].trim() !== "" && !starts(lines[i]))) { body.push(lines[i].replace(/^\s{0,3}>\s?/, "")); i++ }
            out.push({ type: "quote", text: body.join("\n") })
            continue
        }
        if (isItem(line)) {
            const body = [], kind = l => /^\s*\d/.test(l) ? "1" : l.trim()[0], own = line.match(/^\s*/)[0].length
            // To the end of the list: its lines, what is indented under them, a blank line between.
            // Another mark at the same place is another list
            while (i < lines.length) {
                const l = lines[i]
                if (body.length > 0 && isItem(l) && l.match(/^\s*/)[0].length <= own && kind(l) !== kind(line)) break
                if (l.trim() === "") {
                    const next = lines[i + 1]
                    if (next === undefined || !(isItem(next) || /^\s{2,}\S/.test(next))) break
                } else if (!isItem(l) && !/^\s/.test(l) && (starts(l) || lines[i - 1].trim() === "")) break
                body.push(l)
                i++
            }
            for (const b of parted(body)) out.push(b)
            continue
        }
        const body = []
        while (i < lines.length && lines[i].trim() !== "" && !(body.length > 0 && (starts(lines[i]) && !/^\s{4,}/.test(lines[i])))) { body.push(lines[i].trim()); i++ }
        out.push({ type: "text", text: body.join("\n") })
    }
    return out
}

/// A list with code under its items, in pieces: the list up to the code, the code by itself so that
/// it keeps its lines and can be copied, what else the item says, and the list again
function parted(body) {
    const out = []
    let held = [], type = "list"
    const put = () => {
        while (held.length > 0 && held[held.length - 1].trim() === "") held.pop()
        if (held.length > 0) out.push(type === "list" ? { type: "list", text: held.join("\n") } : { type: "text", text: held.map(l => l.trim()).join("\n"), inset: true })
        held = []
    }
    for (let i = 0; i < body.length; i++) {
        const fence = body[i].match(/^(\s*)(`{3,}|~{3,})\s*([^`\s]*)\s*$/)
        if (fence) {
            const code = []
            put()
            for (i++; i < body.length && !body[i].trim().startsWith(fence[2]); i++) code.push(body[i].slice(Math.min(fence[1].length, body[i].match(/^\s*/)[0].length)))
            out.push({ type: "code", lang: fence[3], text: code.join("\n"), inset: true })
            type = "text"
            continue
        }
        if (type === "text" && isItem(body[i])) { put(); type = "list" }
        else if (type === "text" && body[i].trim() === "") { put(); continue }
        held.push(body[i])
    }
    put()
    return out
}

/// The text of a block with its links as the app follows them: a key of a thing leads to it
/// (item:TODO-12), a page to the page beside it (doc:repo/path#anchor), the rest to the browser
function linked(text, repo, path) {
    // Code and links that are there stay as they are
    return String(text).split(/(`[^`]*`|!?\[[^\]]*\]\([^)]*\)|https?:\/\/[^\s)>]+)/).map(part => {
        const link = part.match(/^(!?)\[([^\]]*)\]\(<?([^)\s>]*)>?[^)]*\)$/)
        if (link) return link[1] ? link[2] : "[" + link[2] + "](" + target(link[3], repo, path) + ")"
        if (part.startsWith("`") || part.startsWith("http")) return part
        return part.replace(KEY, "$1[$2](item:$2)")
    }).join("")
}
function target(href, repo, path) {
    if (/^[a-z][a-z0-9+.-]*:/i.test(href)) return href
    const parts = href.split("#"), file = decodeURIComponent(parts[0]), hash = parts[1] ? "#" + parts[1] : ""
    if (!repo) return href
    if (file === "") return "doc:" + repo + "/" + path + hash
    const at = file.startsWith("/") ? [] : String(path).split("/").slice(0, -1)
    for (const p of file.split("/")) {
        if (p === "" || p === ".") continue
        if (p === "..") at.pop(); else at.push(p)
    }
    let full = at.join("/")
    // A folder shows its first page
    if (file.endsWith("/") || full.split("/").pop().indexOf(".") < 0) full += (full === "" ? "" : "/") + "README.md"
    return "doc:" + repo + "/" + encodeURI(full) + hash
}
function escaped(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
/// What stands inside a block as rich text: bold, slanted, struck out, code, links. `look` has the
/// colours of the theme: { link, code, mono }
function html(text, look) {
    // Code and links are put aside first: nothing in them is a mark
    const kept = [], keep = h => { kept.push(h); return "\u0001" + (kept.length - 1) + "\u0002" }
    const code = s => "<span style=\"font-family:'" + look.mono + "'; font-size:12px; background-color:" + look.code + "\">" + escaped(s).replace(/ /g, "&nbsp;") + "</span>"
    const link = (words, href) => "<a href=\"" + escaped(href).replace(/"/g, "%22") + "\" style=\"color:" + look.link + "; text-decoration:none\">" + words + "</a>"
    let s = String(text).replace(/\\([\\`*_{}[\]()#+.!|<>~-])/g, (all, c) => keep(escaped(c)))
    s = s.replace(/(`+)([\s\S]*?[^`])\1(?!`)/g, (all, ticks, c) => keep(code(c.trim())))
    s = s.replace(/!\[([^\]]*)\]\([^)]*\)/g, "$1")
    s = s.replace(/\[([^\]]*)\]\(([^)\s]*)[^)]*\)/g, (all, words, href) => keep(link(marks(escaped(words)), href)))
    s = s.replace(/<?(https?:\/\/[^\s<>)]+[^\s<>).,;:])>?/g, (all, href) => keep(link(escaped(href.replace(/^https?:\/\//, "")), href)))
    s = marks(escaped(s)).replace(/ {2,}\n|&lt;br\s*\/?&gt;/g, "<br>").replace(/\n/g, " ")
    // What was put aside may stand inside what was put aside
    for (let i = 0; i < 4 && s.indexOf("\u0001") >= 0; i++) s = s.replace(/\u0001(\d+)\u0002/g, (all, n) => kept[Number(n)])
    return s
}
function marks(s) {
    return s.replace(/(\*\*|__)(?=\S)([\s\S]*?\S)\1/g, "<b>$2</b>").replace(/(^|[\s(\u0002>"])([*_])(?=\S)([^*_]*?\S)\2(?=[\s).,;:!?"\u0001<]|$)/g, "$1<i>$3</i>").replace(/~~(?=\S)([\s\S]*?\S)~~/g, "<s>$1</s>")
}
/// The first words of a text in one line: no heading, no table, no code. The points of a list are
/// set apart by commas, and what comes after it begins a new sentence
function brief(source) {
    return blocks(source).filter(b => b.type === "text" || b.type === "list" || b.type === "quote").slice(0, 4)
        .map(b => plain(b.text.replace(/[.,;]?\s*\n\s*([-*+]|\d+[.)])\s+/g, ", ").replace(/^\s*([-*+]|\d+[.)])\s+/gm, "").replace(/^\s*>\s?/gm, "")))
        .filter(t => t !== "").reduce((all, t) => all + (all === "" ? "" : /[.!?:,;…]$/.test(all) ? " " : ". ") + t, "").slice(0, 400)
}
/// A list with its lists inside
function list(text, look) {
    const root = { at: -1, items: [] }, stack = [root]
    for (const line of String(text).split("\n")) {
        const m = line.match(/^(\s*)([-*+]|\d{1,3}[.)])\s+(.*)$/)
        if (!m) {
            const top = stack[stack.length - 1], item = top.items[top.items.length - 1]
            if (item && line.trim() !== "") item.text += (item.gap ? "<br>" : "\n") + line.trim()
            if (item) item.gap = line.trim() === ""
            continue
        }
        const at = m[1].length
        while (stack.length > 1 && at < stack[stack.length - 1].at) stack.pop()
        let top = stack[stack.length - 1]
        if (at > top.at) {
            const inside = { at: at, ordered: /\d/.test(m[2]), from: parseInt(m[2]) || 1, items: [] }, owner = top.items[top.items.length - 1]
            if (owner) owner.lists.push(inside); else root.lists = (root.lists || []).concat([inside])
            stack.push(inside)
            top = inside
        }
        const box = m[3].match(/^\[([ xX])\]\s+(.*)$/)
        // look: sparkle because in a rich text the box of a list to tick can only be a letter
        top.items.push({ text: box ? (box[1] === " " ? "\u2610 " : "\u2611 ") + box[2] : m[3], lists: [], gap: false })
    }
    const write = l => (l.ordered ? "<ol start=\"" + l.from + "\">" : "<ul>") + l.items.map(i => "<li style=\"margin-bottom:4px\">" + i.text.split("<br>").map(t => html(t, look)).join("<br>") + i.lists.map(write).join("") + "</li>").join("") + (l.ordered ? "</ol>" : "</ul>")
    return (root.lists || []).map(write).join("")
}

/// "doc:infra/StrixPlan/homelab/roadmap.md#order" as { repo, path, anchor }, else null
function page(link) {
    const m = String(link).match(/^doc:([^/]+\/[^/]+)\/([^#]+)(?:#(.*))?$/)
    return m ? { repo: m[1], path: decodeURI(m[2]), anchor: m[3] || "" } : null
}

/// The page a link means among the pages there are: a folder without a page of its own opens with
/// its overview, else with its first one. "" when there is nothing to read
function place(paths, path) {
    if (paths.indexOf(path) >= 0) return path
    if (!/(^|\/)readme\.md$/i.test(path)) return ""
    const folder = path.replace(/readme\.md$/i, "")
    if (paths.indexOf(folder + "overview.md") >= 0) return folder + "overview.md"
    const first = tree(paths.filter(p => p.startsWith(folder))).find(e => e.path !== "")
    return first ? first.path : ""
}
/// A page of the docs that is named by its address on Forgejo, as a link of the docs; else null
function onForge(link) {
    const m = String(link).match(/^https:\/\/git\.strix-lab\.ch\/([^/]+\/[^/]+)\/src\/branch\/([^/]+)\/([^#?]+\.md)(?:#(.*))?$/i)
    return m ? { repo: m[1], branch: m[2], path: decodeURI(m[3]), anchor: m[4] || "" } : null
}

/// What a page is called by its path: network-concept.md is "Network concept", a README the
/// folder it opens
function title(path) {
    const parts = String(path).split("/"), name = parts.pop().replace(/\.md$/i, "")
    if (/^(readme|index)$/i.test(name)) return parts.length > 0 ? words(parts[parts.length - 1]) : "Overview"
    return words(name)
}
function words(name) {
    const t = String(name).replace(/^\d+[-_ ]/, "").replace(/[-_]+/g, " ").trim()
    return t.charAt(0).toUpperCase() + t.slice(1)
}
/// The pages of a repository as rows of a tree: { name, path, depth, folder }; the first page of a
/// folder is the folder itself (`path`), folders after pages, in the order one counts
function tree(paths) {
    const root = { folders: {}, pages: [], index: "" }
    for (const path of paths) {
        const parts = path.split("/"), file = parts.pop()
        let at = root
        for (const p of parts) at = at.folders[p] = at.folders[p] || { folders: {}, pages: [], index: "" }
        if (/^(readme|index)\.md$/i.test(file) && at !== root) at.index = path
        else at.pages.push(path)
    }
    const out = [], order = (a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" })
    const walk = (node, depth, prefix) => {
        const first = p => /(^|\/)(readme|index)\.md$/i.test(p) ? 0 : 1
        for (const p of node.pages.sort((a, b) => first(a) - first(b) || order(a, b))) out.push({ name: title(p), path: p, depth: depth, folder: "", inside: prefix })
        for (const f of Object.keys(node.folders).sort(order)) {
            const id = prefix + f + "/"
            out.push({ name: words(f), path: node.folders[f].index, depth: depth, folder: id, inside: prefix })
            walk(node.folders[f], depth + 1, id)
        }
    }
    walk(root, 0, "")
    return out
}
if (typeof module !== "undefined") module.exports = { brief, html, list, blocks, linked, target, page, place, onForge, title, words, tree, anchor, plain, cells }
