// The rules of the look (.unslop-anything/chart.md) that can be read from QML. Each names what it
// finds and what to do instead. They look for what is certainly there: what needs an eye stays out.
const { walk } = require("./qml.js")

/// A finding: at a line, of a rule, about something
const rules = {
    plate: "A plate stands on a plate. One per window: set it apart with space or a hair line.",
    dot: "Facts are joined with a middle dot. Give each its place, or write a sentence.",
    colour: "A colour is written out. Take one of Theme, or the light and the dark theme disagree.",
    size: "A size is written out. Take Theme.space…, Theme.radius…, or the textStyle of a Label.",
    font: "A typeface is written out. Take Theme.sans, Theme.serif, Theme.mono, or a textStyle.",
    duration: "A duration is written out. Take Theme.dur…, which is still when less motion is wanted.",
    capitals: "Capitals or spaced letters as a style. Sentence case; weight and space make a heading.",
    dash: "An em dash in a text. A full stop or a comma does it.",
    shout: "An exclamation mark in a text. Say it calmly.",
    sparkle: "A sparkle, a wand or an emoji. Take a sign that says what the thing does, or none.",
    gradient: "A gradient. Plates have the light of StrixUI; nothing else shines.",
    endless: "An animation without an end. Motion answers something, then it is still.",
    flicker: "Under less motion its pass takes 1 ms and begins again: `running` needs `&& !Theme.reducedMotion`.",
    name: "A control without a name for who cannot see it. Give it a text or Accessible.name.",
    pointer: "Only the pointer can press it. Give it a name and the keyboard: activeFocusOnTab, Keys, Accessible.name and a FocusRing.",
    focus: "A control whose focus cannot be seen. Give it a FocusRing or answer to visualFocus.",
    echo: "The grey line says the title again. Let it say something new, or leave it out."
}

// ------------------------------------------------------------------ The words
// What stands for the ${} of a template (qml.js)
const { hole } = require("./qml.js")
const emoji = /\p{Extended_Pictographic}/u
// Signs that are text: ©, ®, ™, arrows, and the figures of a keyboard
const plain = /[©®™↔↕↖-↙↩↪▪▫◻◼◽◾〰〽]/gu
const css = /^#([0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$/i
const sparkles = /^(sparkles?|wand(-.+)?|stars|magic(-.+)?)$/

/// What a text says wrong, whoever writes it
function* said(text) {
    // The bullet of a password stands alone
    if (/\s[·•・]|[·•・]\s|^[·・]$/.test(text)) yield "dot"
    // Alone it stands for a value that is not there
    if (/—/.test(text) && text.trim() !== "—") yield "dash"
    if (/[\p{L})]!(?=\s|$|")/u.test(text.replaceAll(hole, "x"))) yield "shout"
    if (emoji.test(text.replace(plain, "").replace(/[0-9#*]/g, ""))) yield "sparkle"
}

function* inWords(words) {
    for (let i = 0; i < words.length; i++) {
        const t = words[i]
        if (t.kind !== "string" && t.kind !== "template") continue
        // What a program reads in its log is no text of the interface
        const call = words[i - 1] && words[i - 1].text === "(" ? words[i - 2] : null
        if (call && /^(log|warn|error|info|debug|indexOf|split|replace|startsWith|endsWith|includes|test|match)$/.test(call.text)) continue
        for (const rule of said(t.text)) yield { rule, line: t.line, about: t.text }
        if (sparkles.test(t.text)) yield { rule: "sparkle", line: t.line, about: t.text }
    }
}

// ------------------------------------------------------------------ The objects
const steps = { 4: "space1", 8: "space2", 12: "space3", 18: "space4", 26: "space5", 36: "space6", 52: "space7", 68: "space8" }
const corners = { 7: "radiusSm", 12: "radiusMd", 20: "radiusLg", 999: "radiusPill" }
const airs = /^(spacing|rowSpacing|columnSpacing|padding|(left|right|top|bottom|horizontal|vertical)Padding|(anchors\.)?((left|right|top|bottom)M|m)argins?)$/
const named = /^(black|white|red|green|blue|yellow|orange|gray|grey|lightgray|darkgray|cyan|magenta|purple|pink|brown)$/
const last = type => type.split(".").pop()

/// The only number a property is bound to, with its sign; null for anything else
function number(prop) {
    const t = prop.tokens
    if (t.length === 1 && t[0].kind === "number") return +t[0].text
    if (t.length === 2 && t[0].text === "-" && t[1].kind === "number") return -t[1].text
    return null
}
/// A colour written out: "#aabbcc", "white", Qt.rgba(0, 0, 0, 1)
function* painted(prop) {
    const t = prop.tokens
    for (let i = 0; i < t.length; i++) {
        if (t[i].kind === "string" && (css.test(t[i].text) || named.test(t[i].text))) yield t[i]
        if (t[i].text === "Qt" && t[i + 2] && /^(rgba|hsla|hsva)$/.test(t[i + 2].text)) {
            const args = t.slice(i + 4, t.findIndex((e, k) => k > i && e.text === ")"))
            // Nothing in it depends on the theme; black and white shadows are the same in every one
            const figures = args.filter(a => a.kind === "number").map(a => +a.text)
            if (args.every(a => a.kind === "number" || a.text === ",") && !(new Set(figures.slice(0, 3)).size === 1 && figures[0] === 0)) yield { line: t[i].line, text: "Qt." + t[i + 2].text }
        }
    }
}
const isMask = node => node.props.has("layer.enabled") && /^false$/.test((node.props.get("visible") || {}).src || "")
function under(node, test) { for (let p = node.parent; p; p = p.parent) if (test(p)) return p; return null }

function* inObjects(tree) {
    for (const node of walk(tree)) {
        const type = last(node.type)
        for (const [key, prop] of node.props) {
            const name = key.split(".").pop(), n = number(prop)
            // A mask is a shape, its colour is never seen
            if (/colou?r$|^(tint|ink|fill|stroke)/i.test(name) && !isMask(node) && !under(node, isMask))
                for (const t of painted(prop)) yield { rule: "colour", line: t.line, about: name + ": " + t.text }
            if (key === "font.pixelSize" || key === "font.pointSize") {
                if (prop.tokens.length > 0 && !prop.tokens.some(t => t.kind === "name")) yield { rule: "size", line: prop.line, about: key + ": " + prop.src }
            }
            if (airs.test(key) && n !== null && Math.abs(n) > 3) yield { rule: "size", line: prop.line, about: key + ": " + n + (steps[Math.abs(n)] ? ", which is Theme." + steps[Math.abs(n)] : ", which is no step of the scale") }
            if (/^radius$|Radius$/.test(name) && n !== null && corners[n]) yield { rule: "size", line: prop.line, about: key + ": " + n + ", which is Theme." + corners[n] }
            if (key === "font.family" && prop.tokens.some(t => t.kind === "string" && t.text !== "")) yield { rule: "font", line: prop.line, about: key + ": " + prop.src }
            if (name === "duration" && /Animation$|^PauseAnimation$|^Behavior$/.test(type) && n !== null && n > 1) yield { rule: "duration", line: prop.line, about: "duration: " + n }
            if (key === "font.capitalization" && /AllUppercase|SmallCaps/.test(prop.src)) yield { rule: "capitals", line: prop.line, about: prop.src }
            if (key === "font.letterSpacing" && n !== null && n > 0.5) yield { rule: "capitals", line: prop.line, about: "letterSpacing: " + n }
            // The first letter of a sentence is no style
            if (name === "text" && prop.tokens.some((t, i) => t.text === "toUpperCase" && !/^(charAt|0)$/.test((prop.tokens[i - 3] || {}).text) && !/^0$/.test((prop.tokens[i - 3] || {}).text))) yield { rule: "capitals", line: prop.line, about: "toUpperCase()" }
            if (name === "loops" && (/Infinite/.test(prop.src) || n === -1)) {
                yield { rule: "endless", line: prop.line, about: type }
                if (!/reducedMotion|\bcalm\b/.test((node.props.get("running") || {}).src || "")) yield { rule: "flicker", line: prop.line, about: type }
            }
        }
        if (/^(Linear|Radial|Conical)?Gradient$/.test(type)) yield { rule: "gradient", line: node.line, about: type }
        yield* unseen(node, type)
        yield* pressed(node, type)
        yield* repeated(node)
    }
}

// ------------------------------------------------------------------ Names and focus
const signsOnly = /^(IconButton|DockTool)$/
const values = /^(Switch|Slider|TextField|SearchField|Dial)$/
/// Accessible.name, or what the parts of the desktop make one of
const names = ["Accessible.name", "field.Accessible.name", "text", "label", "name", "placeholderText"]
const top = node => under(node, p => !p.parent) || node
const calls = node => names.some(n => node.props.has(n) && node.props.get(n).src !== '""')
/// Over the borders of the files, as with the plates: what a component of ours begins with (a file, or
/// a component written inside one) may leave the name to those who use it, so it is asked of them
function* nameless(files) {
    const own = new Map(files.map(f => [f.name, f.tree]))
    for (const f of files) {
        const inside = new Map([...walk(f.tree)].flatMap(n => n.components.map(c => [c.name, c.node])))
        const parts = new Set(inside.values())
        for (const node of walk(f.tree)) {
            if (node === f.tree || parts.has(node)) continue
            let is = node, named = false
            for (let hops = 0; is && hops < 6 && !named; hops++) {
                named = calls(is)
                const type = last(is.type)
                if (signsOnly.test(type) || values.test(type)) break
                is = inside.get(type) || own.get(type)
            }
            if (is && !named) for (const x of unnamed(node, last(is.type))) yield { file: f.path, ...x, about: last(node.type) }
        }
    }
}
function* unnamed(node, type) {
    if (!signsOnly.test(type) && !values.test(type)) return
    if (calls(node)) return
    if (under(node, p => (p.props.get("Accessible.ignored") || {}).src === "true")) return
    // The row of a setting gives its title to what stands in it (SettingsRow)
    if (values.test(type) && under(node, p => /Row$/.test(p.type) && p.props.has("title"))) return
    // Who uses the component names it: property alias placeholderText: field.placeholderText
    if (node.id && [...top(node).props.values()].some(p => names.some(n => p.src === node.id + "." + n))) return
    yield { rule: "name", line: node.line, about: type }
}

/// What a TapHandler or a MouseArea makes a button of. Behind everything (the scrim that closes) and
/// beside a control of its own it is only a shorter way
const bare = /^(Item|Rectangle|Icon|Label|Row|Column|Surface|FocusScope)$/
function* pressed(node, type) {
    const on = node.parent
    if (!/^(TapHandler|MouseArea)$/.test(type) || !on || !bare.test(last(on.type))) return
    const act = ["onTapped", "onClicked", "onSingleTapped"].map(k => node.props.get(k)).find(p => p)
    if (!act || act.tokens.length === 0 || /BackButton|RightButton|MiddleButton/.test((node.props.get("acceptedButtons") || { src: "" }).src)) return
    const says = n => [...n.props.keys()].some(k => k.startsWith("Accessible."))
    if (says(on) || on.children.some(c => /Focus$/.test(c.type) || says(c))) return
    // A key of the same thing does the same: Escape and a click on the scrim
    if ([...on.props].some(([key, p]) => key.startsWith("Keys.on") && p.src.includes(act.src))) return
    yield { rule: "pointer", line: node.line, about: type + " on " + on.type + ": " + act.src }
}

const templates = /^T\.(AbstractButton|Button|CheckBox|ItemDelegate|RadioButton|Slider|Switch|TextField|TabButton|ComboBox)$/
const sees = /visualFocus|activeFocus|FocusRing/
/// What one writes into shows its caret, and that is where the keys go
const writes = node => /^(TextEdit|TextInput)$/.test(node.type) || ["readOnly", "cursorDelegate"].some(k => node.props.has(k))
function* unseen(node, type) {
    // Its own stop is no answer to the focus
    const prop = node.props.get("activeFocusOnTab"), stops = prop && !/^false$/.test(prop.src)
    if (!templates.test(node.type) && !stops || /Qt.NoFocus$/.test((node.props.get("focusPolicy") || { src: "" }).src)) return
    if (writes(node)) return
    // Or something beside it answers: the line over a page, by its id
    const seen = t => t.text === node.id, asked = (p, i) => (p.tokens[i + 1] || {}).text === "." && sees.test((p.tokens[i + 2] || {}).text || "")
    if (node.id) for (const n of walk(top(node))) for (const p of n.props.values()) if (p.tokens.some((t, i) => seen(t) && asked(p, i))) return
    for (const n of walk(node)) {
        if (sees.test(n.type)) return
        for (const [key, p] of n.props) if (key !== "activeFocusOnTab" && (sees.test(key) || p.tokens.some(t => sees.test(t.text)))) return
    }
    yield { rule: "focus", line: node.line, about: type }
}

// ------------------------------------------------------------------ The grey line
const small = new Set("a an and are as at be by for from has in is it its of on or that the then this to what when which with your you one every each all".split(" "))
// "Deletes the notes" and "Delete the note" are the same words
const stem = w => w.toLowerCase().replace(/(ing|ed|es|s)$/, "").replace(/e$/, "")
const content = s => s.split(/[^\p{L}\p{N}]+/u).filter(w => w !== "" && !small.has(w.toLowerCase())).map(stem)
/// The second line has hardly a word that the title has not
function echoes(title, line) {
    const has = new Set(content(title)), all = content(line)
    if (has.size === 0 || all.length === 0) return false
    const fresh = all.filter(w => !has.has(w)).length
    return fresh === 0 || all.length > fresh && fresh <= 1 && [...has].every(w => all.includes(w))
}
const only = prop => prop && prop.tokens.length === 1 && prop.tokens[0].kind === "string" ? prop.tokens[0].text : null
function* repeated(node) {
    const title = only(node.props.get("title")) || only(node.props.get("reading"))
    if (title) for (const key of ["text", "about", "help", "summary", "caption", "note", "detail"]) {
        const line = only(node.props.get(key))
        if (line && echoes(title, line)) yield { rule: "echo", line: node.props.get(key).line, about: title + " / " + line }
    }
    // Two labels under each other, the second one smaller
    for (let i = 1; i < node.children.length; i++) {
        const [over, below] = [node.children[i - 1], node.children[i]]
        if (last(over.type) !== "Label" || last(below.type) !== "Label") continue
        const quiet = n => /caption|micro/.test((n.props.get("textStyle") || { src: "" }).src)
        const a = only(over.props.get("text")), b = only(below.props.get("text"))
        if (a && b && quiet(below) && !quiet(over) && echoes(a, b)) yield { rule: "echo", line: below.line, about: a + " / " + b }
    }
}

module.exports = { rules, said, inWords, inObjects, nameless, echoes, last, under }
