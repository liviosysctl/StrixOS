// Reads QML far enough to judge how a surface is built: its words, and the tree of its objects with
// what is bound to them. No types and no imports: it knows what is written, not what it means.
//   const { tree, words } = require("./qml.js").read(text)
// tree: { type, line, id, props, children, components, functions, parent, via }
//   props: Map of name → { line, tokens, src, value }; `font { family: x }` is "font.family", an
//     object bound to a property is its value
//   via: the property an object hangs on, "" for a plain child
// words: the tokens of the whole file: { kind, text, line, col }; kind is name, number, string,
//   template, regex, sign or comment. A string's text is what it says, without its quotes.

const isName = c => /[\p{L}_$]/u.test(c)
/// Stands in the text of a template for what is put in there
const hole = String.fromCodePoint(0xfffc)
const signs = [">>>=", "...", "===", "!==", "**=", "<<=", ">>=", ">>>", "&&=", "||=", "??=", "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "++", "--", "+=", "-=", "*=", "/=", "%=", "**", "<<", ">>"]
// After these a slash begins a regular expression, not a division
const before = /^(return|typeof|case|in|of|new|delete|void|throw|else|do)$/

function tokens(text) {
    const out = []
    let i = 0, line = 1, start = 0
    const push = (kind, from, said) => { out.push({ kind, text: said, line, col: from - start + 1, from, to: i }) }
    const last = () => { for (let k = out.length - 1; k >= 0; k--) if (out[k].kind !== "comment") return out[k]; return null }
    const plain = s => s.replace(/\\(u\{[0-9a-f]+\}|u[0-9a-f]{4}|x[0-9a-f]{2}|[\s\S])/gi, (all, e) => /^[ux]./.test(e)
        ? String.fromCodePoint(parseInt(e.replace(/[ux{}]/g, ""), 16)) : ({ n: "\n", t: "\t", r: "\r", "\n": "" })[e] ?? e)
    while (i < text.length) {
        const c = text[i], from = i
        if (c === "\n") { i++; line++; start = i; continue }
        if (/\s/.test(c)) { i++; continue }
        if (text.startsWith("//", i)) { while (i < text.length && text[i] !== "\n") i++; push("comment", from, text.slice(from + 2, i)); continue }
        if (text.startsWith("/*", i)) {
            const end = text.indexOf("*/", i + 2)
            i = end < 0 ? text.length : end + 2
            const said = text.slice(from, i)
            push("comment", from, said)
            for (const n of said.matchAll(/\n/g)) { line++; start = from + n.index + 1 }
            continue
        }
        if (c === '"' || c === "'") {
            i++
            while (i < text.length && text[i] !== c && text[i] !== "\n") i += text[i] === "\\" ? 2 : 1
            i++
            push("string", from, plain(text.slice(from + 1, i - 1)))
            continue
        }
        if (c === "`") {
            // The words of a template; what stands in ${} is left out of them
            let said = "", depth = 0
            i++
            while (i < text.length && !(text[i] === "`" && depth === 0)) {
                if (text[i] === "\\") { if (depth === 0) said += plain(text.slice(i, i + 2)); i += 2; continue }
                if (depth === 0 && text.startsWith("${", i)) { depth = 1; i += 2; said += hole; continue }
                if (depth > 0) depth += text[i] === "{" ? 1 : text[i] === "}" ? -1 : 0
                else said += text[i]
                i++
            }
            i++
            push("template", from, said)
            for (const n of text.slice(from, i).matchAll(/\n/g)) { line++; start = from + n.index + 1 }
            continue
        }
        if (/[0-9]/.test(c) || c === "." && /[0-9]/.test(text[i + 1] || "")) {
            i += /^0[xob][0-9a-f]+|^[0-9]*\.?[0-9]*(e[+-]?[0-9]+)?/i.exec(text.slice(i))[0].length
            push("number", from, text.slice(from, i))
            continue
        }
        if (isName(c)) {
            while (i < text.length && (isName(text[i]) || /[0-9]/.test(text[i]))) i++
            push("name", from, text.slice(from, i))
            continue
        }
        const l = last()
        if (c === "/" && (!l || l.kind === "sign" && !/^[)\]}]$/.test(l.text) || l.kind === "name" && before.test(l.text))) {
            let within = false
            i++
            while (i < text.length && text[i] !== "\n" && (within || text[i] !== "/")) {
                if (text[i] === "\\") i++
                else if (text[i] === "[") within = true
                else if (text[i] === "]") within = false
                i++
            }
            i++
            while (/[a-z]/.test(text[i] || "")) i++
            push("regex", from, text.slice(from, i))
            continue
        }
        const sign = signs.find(s => text.startsWith(s, i)) || c
        i += sign.length
        push("sign", from, sign)
    }
    return out
}

// A line that ends or begins with one of these goes on
const goesOn = /^(\+|-|\*|\/|%|\*\*|&&|\|\||\?\?|\?|:|\.|\?\.|,|=|==|===|!=|!==|<|>|<=|>=|<<|>>|>>>|&|\||\^|=>|\+=|-=)$/
const open = { "(": ")", "[": "]", "{": "}" }
const bound = ["property", "readonly", "required", "default", "signal", "function", "component", "enum"]

function read(text) {
    const words = tokens(text), all = words.filter(t => t.kind !== "comment")
    let at = 0
    const is = (s, n = 0) => !!all[at + n] && all[at + n].kind === "sign" && all[at + n].text === s
    const name = (n = 0) => !!all[at + n] && all[at + n].kind === "name"
    const fail = what => { const t = all[at] || all[all.length - 1] || { line: 1 }; throw new Error("line " + t.line + ": " + what + (t.text ? ", found " + JSON.stringify(t.text) : "")) }

    /// Over a pair of brackets, to what follows it
    function over() {
        const stack = []
        do {
            const t = all[at]
            if (!t) fail("a bracket is not closed")
            if (t.kind === "sign" && open[t.text]) stack.push(open[t.text])
            else if (t.kind === "sign" && t.text === stack[stack.length - 1]) stack.pop()
            at++
        } while (stack.length > 0)
    }
    /// An expression or a block of JavaScript, up to where the line of QML ends
    function script() {
        const from = at
        if (is("{")) over()
        else while (all[at]) {
            const t = all[at], p = all[at - 1]
            // if (a) b; else c
            if (is(";") && name(1) && all[at + 1].text === "else") { at++; continue }
            if (t.kind === "sign" && (t.text === ";" || t.text === "}" || t.text === ")" || t.text === "]")) break
            if (at > from && t.line > p.line && !(p.kind === "sign" && goesOn.test(p.text)) && !(t.kind === "sign" && goesOn.test(t.text))
                && !(p.kind === "sign" && p.text === ")" && /^(if|for|while)$/.test(all[from].text)) && !(t.kind === "name" && t.text === "else") && !(p.kind === "name" && before.test(p.text))) break
            // A statement with an arrow or an if takes its block with it
            if (t.kind === "sign" && open[t.text]) over()
            else at++
        }
        const taken = all.slice(from, at)
        return { tokens: taken, src: taken.length > 0 ? text.slice(taken[0].from, taken[taken.length - 1].to) : "" }
    }
    function path() {
        let s = all[at++].text
        while (is(".") && name(1)) { s += "." + all[at + 1].text; at += 2 }
        return s
    }
    /// Whether an object starts here: Name.Name {
    function object() {
        let n = 0
        if (!name()) return false
        while (is(".", n + 1) && name(n + 2)) n += 2
        return is("{", n + 1) && /^[A-Z]/.test(all[at + n].text)
    }
    function whole(parent, via) {
        const node = { type: "", line: all[at].line, col: all[at].col, id: "", props: new Map(), children: [], components: [], functions: [], parent, via: via || "" }
        node.type = path()
        if (!is("{")) fail("{ of " + node.type + " expected")
        body(node, "")
        return node
    }
    function bind(node, key, line) {
        const prop = { line, tokens: [], src: "", value: null, values: [] }
        if (object()) { prop.value = whole(node, key); prop.values = [prop.value] }
        else if (is("[") && (() => { at++; const o = object(); at--; return o })()) {
            at++
            while (!is("]")) { if (is(",")) at++; else prop.values.push(whole(node, key)) }
            at++
        } else Object.assign(prop, script())
        node.props.set(key, prop)
    }
    function body(node, prefix) {
        at++
        while (!is("}")) {
            const t = all[at]
            if (!t) fail("} of " + node.type + " expected")
            if (is(";") || is(",")) { at++; continue }
            if (is("@")) { at += 2; if (is("(")) over(); continue }
            if (t.kind !== "name") fail("a name expected in " + node.type)
            const next = all[at + 1] || {}
            if (bound.includes(t.text) && next.kind === "name") {
                if (t.text === "function") {
                    const called = next.text
                    at += 2
                    if (is("(")) over()
                    if (is(":")) { at++; path() }
                    const from = at
                    over()
                    node.functions.push({ name: called, line: t.line, tokens: all.slice(from, at) })
                } else if (t.text === "signal") {
                    at += 2
                    if (is("(")) over()
                } else if (t.text === "component") {
                    at += 2
                    if (!is(":")) fail(": of the component expected")
                    at++
                    node.components.push({ name: next.text, node: whole(node, "component") })
                } else if (t.text === "enum") { at += 2; over() } else {
                    while (name() && bound.includes(all[at].text)) at++
                    // `default property alias x: y`, `property list<Item> x: []`
                    path()
                    if (is("<")) { while (!is(">")) at++; at++ }
                    const own = all[at++].text
                    if (is(":")) { at++; bind(node, own, t.line) } else node.props.set(own, { line: t.line, tokens: [], src: "", value: null, values: [], declared: true })
                }
                continue
            }
            const key = path()
            if (is(":")) {
                at++
                if (prefix === "" && key === "id") { node.id = all[at++].text; continue }
                bind(node, prefix + key, t.line)
            } else if (is("{")) {
                if (/^[A-Z]/.test(key.split(".").pop())) { at -= 2 * key.split(".").length - 1; node.children.push(whole(node, "")) } else body(node, prefix + key + ".")
            } else if (name() && all[at].text === "on") {
                // NumberAnimation on x { }
                at++
                const on = path(), child = { type: key, line: t.line, col: t.col, id: "", props: new Map(), children: [], components: [], functions: [], parent: node, via: "on " + on }
                body(child, "")
                node.children.push(child)
            } else fail("a value for " + key + " expected")
        }
        at++
    }

    while (name() && (all[at].text === "import" || all[at].text === "pragma")) {
        const line = all[at].line
        while (all[at] && all[at].line === line && !is(";")) at++
        if (is(";")) at++
    }
    if (!object()) fail("an object expected")
    const root = whole(null, "")
    if (all[at]) fail("nothing more expected")
    return { tree: root, words }
}

/// Every object below and with `node`, in the order they are written
function* walk(node) {
    yield node
    const below = [...node.children, ...node.components.map(c => c.node), ...[...node.props.values()].flatMap(p => p.values)]
    for (const b of below.sort((a, b) => a.line - b.line || a.col - b.col)) yield* walk(b)
}

module.exports = { read, tokens, walk, hole }
