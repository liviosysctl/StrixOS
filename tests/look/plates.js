// Plates that stand on plates, over the borders of the files: a component that is used inside a
// plate and draws one itself. A window is a plate, a panel of the layer shell is only the room for
// one, and what opens over the page starts anew.
const { walk } = require("./qml.js")
const { last, under } = require("./rules.js")

const plates = /^(Surface|Card|SlantCard|SettingGroup|Panel|Widget|LogStream|Approval)$/
const windows = /^(FloatingWindow|ApplicationWindow|Window)$/
const rooms = /^(PanelWindow|PopupWindow|Popup|Menu|ToolTip|Dialog|WlSessionLockSurface|ShellRoot|Scope)$/
// What a Loader brings into a window by its name, which cannot be read from its words
const brought = [
    { by: "StrixAppWindow", is: /^StrixApp[A-Z]/, not: /^StrixApp(Window|Data)$/ },
    { by: "SettingsWindow", is: /^Settings[A-Z]/, not: /^Settings(Window|Index|Use|Machine)$/ }
]

const src = (node, key) => (node.props.get(key) || { src: "" }).src
/// Something to read or to choose from stands in it
const holds = node => [...walk(node)].some(n => n !== node && n.via !== "background" && /^(Label|Text|TextEdit|ListView|Repeater|Loader|Column|Row|Grid|Flow|Flickable)$/.test(last(n.type)))
/// As high as a control, a mark or a bar that fills
const low = /^(\d|[12]\d|3[0-6]|Theme\.(control|mark|icon|space[1-6]))( [-+] (\d|Theme\.space[12]))?$/
/// A Rectangle that is drawn as a plate: always there, with round corners, and it holds something.
/// What is seen only under the pointer or when chosen is a state, what is as high as a control is one
function drawn(node) {
    if (last(node.type) !== "Rectangle" || !node.props.has("radius") || node.via === "background" || node.via === "indicator") return false
    if (["height", "implicitHeight"].some(key => low.test(src(node, key)))) return false
    const seen = key => node.props.has(key) && !/transparent|\? *Theme\.alpha\([^)]*, 0\)/.test(src(node, key))
    return (seen("color") || seen("border.color") && src(node, "border.width") !== "0") && holds(node)
}

/// files: [{ name, path, tree }]
function* stacked(files) {
    const by = new Map(files.map(f => [f.name, f]))
    const own = (file, type) => file.inline.get(type) || (by.get(type) || {}).tree
    for (const f of files) f.inline = new Map([...walk(f.tree)].flatMap(n => n.components.map(c => [c.name, c.node])))
    /// The object a type draws, followed to the end; "plate", "window", "room" or ""
    const seen = new Set()
    function is(file, node) {
        const type = last(node.type)
        if (windows.test(type)) return "window"
        if (rooms.test(type)) return "room"
        if (plates.test(type) && !by.has(type)) return "plate"
        if (drawn(node)) return "plate"
        const made = own(file, type)
        if (!made || made === node || seen.has(made)) return ""
        seen.add(made)
        const kind = is(by.get(type) && !file.inline.has(type) ? by.get(type) : file, made)
        seen.delete(made)
        return kind
    }
    const kind = new Map()
    for (const f of files) for (const n of walk(f.tree)) kind.set(n, is(f, n))

    /// The plate an object stands on in its own file; null where a new room begins, undefined where
    /// that is for the file to say that uses it
    function ground(file, node) {
        for (let p = node.parent, was = node; p; was = p, p = p.parent) {
            // Where a component is written says nothing about where it stands
            if (was.via === "component") return inside.get(was) || null
            if (kind.get(p) === "plate" || kind.get(p) === "window") return p
            if (kind.get(p) === "room") return null
        }
        return undefined
    }
    // Which files stand on a plate of another: over and over, until nothing new is found
    const inside = new Map()
    for (let more = true; more;) {
        more = false
        for (const f of files) for (const n of walk(f.tree)) {
            const type = last(n.type), made = own(f, type)
            if (!made || inside.has(made)) continue
            const on = ground(f, n), from = on || (on === undefined ? inside.get(f.tree) : null)
            if (from) { inside.set(made, from); more = true }
        }
        for (const b of brought) for (const f of files) if (b.is.test(f.name) && !b.not.test(f.name) && !inside.has(f.tree) && by.has(b.by)) {
            const from = inside.get(by.get(b.by).tree)
            if (from) { inside.set(f.tree, from); more = true }
        }
    }
    const where = new Map(files.flatMap(f => [...walk(f.tree)].map(n => [n, f])))
    for (const f of files) for (const n of walk(f.tree)) {
        if (kind.get(n) !== "plate") continue
        // A component of our own is named once, where it draws its plate
        const type = last(n.type)
        if (own(f, type) && !drawn(n)) continue
        const g = ground(f, n), on = g || (g === undefined ? inside.get(f.tree) : null)
        if (on) yield { file: f, rule: "plate", line: n.line, about: type + " on the " + last(on.type) + " of " + where.get(on).path.split("/").pop() }
    }
}

module.exports = { stacked, drawn }
