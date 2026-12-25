// The check of the look, checked: every rule with what it must find and what it must let stand.
// node tests/look-test.js
const { judge, compare, entry } = require("./look.js")
const { read, walk } = require("./look/qml.js")
const { echoes } = require("./look/rules.js")
let passed = 0, failed = 0
function is(what, got, want) {
    const a = JSON.stringify(got), b = JSON.stringify(want)
    if (a === b) passed++; else { failed++; console.log("FAIL " + what + "\n  got  " + a + "\n  want " + b) }
}
/// The rules a file breaks, with their lines
const of = (text, more = {}) => judge([{ path: "shell/qml/One.qml", text }, ...Object.entries(more).map(([n, t]) => ({ path: "shell/qml/" + n, text: t }))]).map(x => x.rule + " " + x.line)
const page = inner => "import QtQuick\nItem {\n" + inner + "\n}"
const breaks = (what, inner, rule) => is(what, of(page(inner)), [rule + " 3"])
const stands = (what, inner) => is(what, of(page(inner)), [])

// ------------------------------------------------------------------ The reader
const tree = read(`import QtQuick
// a comment { with a bracket
Item {
    id: root
    property var list: [{ a: 1 }, { b: "}" }]
    readonly property string words: list.length > 0
        ? "yes" : \`no \${list.map(l => { return l.a })} left\`
    function go(a, b): bool { if (a) { return /[/}]/.test(b) } return false }
    font { family: "X"; pixelSize: 3 }
    onListChanged: if (list) go(); else words
    component Part: Rectangle { color: "red" }
    states: [State { name: "a" }, State { name: "b" }]
    NumberAnimation on x { duration: 3 }
    Column { Label { text: "one" } Label { text: "two" } }
}`).tree
is("the objects of a file, in their order", [...walk(tree)].map(n => n.type), ["Item", "Rectangle", "State", "State", "NumberAnimation", "Column", "Label", "Label"])
is("what is bound, a group taken apart", [...tree.props.keys()], ["list", "words", "font.family", "font.pixelSize", "onListChanged", "states"])
is("an expression over two lines", tree.props.get("words").src.split("\n").length, 2)
is("the ways an object hangs on another", [...walk(tree)].map(n => n.via), ["", "component", "states", "states", "on x", "", "", ""])
is("what cannot be read is a finding", of("Item {\n  x: 1"), ["unreadable 1"])

// ------------------------------------------------------------------ The words
breaks("two facts and a dot", 'Label { text: name + " · " + size }', "dot")
breaks("a dot between what is joined", 'Label { text: parts.join(" • ") }', "dot")
stands("the bullet of a password", 'TextInput { passwordCharacter: "•" }')
breaks("an em dash", 'Label { text: "Saved — nothing to do" }', "dash")
stands("a dash for a value that is not there", 'Label { text: value || "—" }')
breaks("a shout", 'Label { text: "All done!" }', "shout")
stands("what JavaScript denies", "Label { visible: !!name && name !== other }")
stands("a word for a program", 'Item { Component.onCompleted: console.warn("Gone!") }')
breaks("a sparkle", 'Icon { name: "sparkles" }', "sparkle")
breaks("an emoji", 'Label { text: "Ready \u{1F680}" }', "sparkle")
stands("arrows and signs of law", 'Label { text: "↑ © ×" }')

// ------------------------------------------------------------------ Written out instead of taken
breaks("a colour", 'Rectangle { color: "#c8102e" }', "colour")
breaks("a colour by its name", 'Label { color: on ? "white" : Theme.text }', "colour")
breaks("a colour by its parts", "Rectangle { border.color: Qt.rgba(1, 0, 0, 1) }", "colour")
stands("no colour", 'Rectangle { color: "transparent" }')
stands("a mask", 'Rectangle { layer.enabled: true; visible: false; color: "black" }')
stands("a shadow", "MultiEffect { shadowColor: Qt.rgba(0, 0, 0, 0.5) }")
breaks("the size of a text", "Label { font.pixelSize: 13 }", "size")
stands("a size that depends on something", "Label { font.pixelSize: root.size }")
breaks("a gap that is a step", "Row { spacing: 8 }", "size")
breaks("a gap that is none", "Row { spacing: 10 }", "size")
stands("a hair", "Row { spacing: 2 }")
breaks("corners", "Rectangle { radius: 16 }", "size")
breaks("a typeface", 'Label { font.family: "Inter" }', "font")
breaks("a duration", "NumberAnimation { duration: 200 }", "duration")
stands("the time of a film", "Timer { interval: 200 }")

// ------------------------------------------------------------------ Style
breaks("capitals", "Label { font.capitalization: Font.AllUppercase }", "capitals")
breaks("spaced letters", "Label { font.letterSpacing: 1.5 }", "capitals")
breaks("capitals made on the way", "Label { text: name.toUpperCase() }", "capitals")
stands("the first letter of a sentence", "Label { text: name[0].toUpperCase() + name.slice(1) }")
breaks("a gradient", "LinearGradient { }", "gradient")
breaks("it goes on for ever", "RotationAnimator { loops: Animation.Infinite; duration: Theme.durLoop; running: !Theme.reducedMotion }", "endless")

// ------------------------------------------------------------------ Names, keyboard, focus
breaks("a sign alone", 'IconButton { iconName: "x" }', "name")
stands("a sign with a name", 'IconButton { iconName: "x"; Accessible.name: "Close" }')
stands("a field named through its inner one", 'TextField { field.Accessible.name: "Title" }')
breaks("a switch alone", "Switch { checked: on }", "name")
is("a switch in the row that names it", of(page('SettingsRow { title: "Sound"\nSwitch { } }')), [])
is("a field that is named where it is used", of('import QtQuick\nItem {\n  property alias placeholderText: field.placeholderText\n  SearchField { id: field }\n}'), [])
is("a field that leaves its name to who uses it", of(page("Line { }\nLine { Accessible.name: \"Volume\" }"), { "Line.qml": "Slider {\n}" }), ["name 3"])
is("a sign of ours that has its name already", of(page("Bin { }"), { "Bin.qml": 'IconButton {\n  Accessible.name: "Delete"\n}' }), [])
is("a component inside the file", of(page('component Key: IconButton { iconName: "x" }\nKey { }\nKey { text: "Back" }')), ["name 4"])
stands("what the arrows walk through, not Tab", "T.AbstractButton { focusPolicy: Qt.NoFocus }")
breaks("only for the pointer", "Rectangle { TapHandler { onTapped: root.go() } }", "pointer")
stands("for the keyboard too", 'Rectangle { TapHandler { onTapped: root.go() } StrixAppFocus { name: "Go" } }')
stands("the way back of a mouse", "Item { MouseArea { acceptedButtons: Qt.BackButton; onClicked: root.back() } }")
stands("a scrim that Escape closes too", "Rectangle { Keys.onEscapePressed: root.shut()\nMouseArea { onClicked: root.shut() } }")
breaks("a scrim with another key", "Rectangle { Keys.onEscapePressed: root.back(); MouseArea { onClicked: root.shut() } }", "pointer")
breaks("a focus nobody sees", "T.Button { text: name }", "focus")
breaks("a stop nobody sees", 'Item { activeFocusOnTab: true; Accessible.name: "List" }', "focus")
is("a line beside it that answers", of(page("Item { id: sheet; activeFocusOnTab: true }\nRectangle { color: sheet.activeFocus ? Theme.focus : Theme.border }")), [])
stands("a text one writes into, which shows its caret", 'TextEdit { activeFocusOnTab: true; Accessible.name: "Message" }')
stands("a ring", "T.Button { text: name; FocusRing { } }")
stands("an answer to the focus", "T.Button { text: name; background: Rectangle { border.color: parent.visualFocus ? Theme.focus : Theme.border } }")

// ------------------------------------------------------------------ The grey line
is("it says the title again", [echoes("Default apps", "The default apps"), echoes("Sound", "Sounds of the desktop"), echoes("Delete the note", "Deletes this note")], [true, true, true])
is("it says something new", [echoes("Trash", "Empty"), echoes("Time zone", "Follows where you are"), echoes("Keys", "Tokens and SSH keys")], [false, false, false])
breaks("in a row", 'SettingsRow { title: "Default apps"; text: "Your default apps" }', "echo")
breaks("in two labels", 'Column { Label { text: "Sound" } Label { textStyle: "caption"; text: "The sound" } }', "echo")

// ------------------------------------------------------------------ Plates
breaks("a plate on a plate", "Surface { Surface { Label { } } }", "plate")
breaks("a box that is drawn on one", "Surface { Rectangle { radius: 4; border.width: 1; border.color: Theme.border; Label { } } }", "plate")
stands("two beside each other", "Row { Surface { } Surface { } }")
stands("a line", "Surface { Rectangle { height: Theme.lineHair; color: Theme.border } }")
stands("a state", 'Surface { Rectangle { radius: 4; color: over ? Theme.surfaceRaised : "transparent"; Label { } } }')
stands("a bar that fills", "Surface { Rectangle { radius: 4; height: Theme.space4; border.width: 1; border.color: Theme.border; Row { } } }")
stands("a control", "Surface { Rectangle { radius: 4; height: Theme.control; border.width: 1; border.color: Theme.border; Label { } } }")
stands("what opens over it", "Surface { Popup { Surface { Label { } } } }")
is("on the window of another file", of("import QtQuick\nFloatingWindow { Two { } }", { "Two.qml": "import QtQuick\nItem {\n  Surface { }\n}" }), ["plate 3"])
is("over three files, named where it is drawn", of("import QtQuick\nSurface { Two { } }", { "Two.qml": "Item { Three { } }", "Three.qml": "Card { }" }), ["plate 1"])
is("a component stands where it is used, not where it is written", of(page("Surface { component Part: Surface { } }\nPart { }")), [])
is("a page the window loads by its name", of("FloatingWindow { SettingsWindow { } }", { "SettingsWindow.qml": "Item { }", "SettingsSound.qml": "Item { Surface { } }" }), ["plate 1"])

// ------------------------------------------------------------------ Less motion
const loop = running => `Item { NumberAnimation on x { // look: endless because one waits for an answer here
    loops: Animation.Infinite; ${running} } }`
is("a loop that takes 1 ms and begins again", of(page(loop("running: root.busy"))).filter(x => /flicker/.test(x)).length, 1)
is("one without a word about when it runs", of(page(loop(""))).filter(x => /flicker/.test(x)).length, 1)
is("one that stands still then", of(page(loop("running: root.busy && !Theme.reducedMotion"))).filter(x => /flicker/.test(x)), [])
is("Aperture is asked for this and nothing else", judge([{ path: "shell/qml/ApOne.qml", text: 'Rectangle { color: "white"; NumberAnimation on x { loops: Animation.Infinite; running: true } }' },
    { path: "shell/qml/ApTwo.qml", text: "Item { NumberAnimation on x { loops: Animation.Infinite; running: seen && !ApStyle.calm } }" }]).map(x => x.rule), ["flicker"])

// ------------------------------------------------------------------ Exceptions and the baseline
stands("with a reason beside it", 'Rectangle { color: "white" } // look: colour because the loupe shows what the screen shows')
is("with a reason above it", of(page("// look: gradient because the end of a list fades where it goes on\nGradient { }")), [])
is("without a reason", of(page('Rectangle { color: "white" } // look: colour because yes')), ["exception 3"])
is("that excuses nothing", of(page("Item { } // look: colour because it was red once upon a time")), ["exception 3"])
is("Aperture has a look of its own", /ApCard|mount/.test(JSON.stringify(judge([]))), false)
const found = judge([{ path: "shell/qml/One.qml", text: page("Row { spacing: 8 }\nRow { spacing: 8 }") }]), line = entry(found[0])
is("what stood before may stand", compare(found, [line, line]), { fresh: [], gone: [] })
is("one more is one too many", compare(found, [line]).fresh.length, 1)
is("what is gone has to leave the list", compare([], [line]).gone, [line])
is("texts in tables", judge([{ path: "shell/menu.toml", text: '[[item]]\ntitle = "Sound"\ndetail = "Louder · quieter"\n' }]).map(x => x.rule + " " + x.line), ["dot 3"])

console.log(passed + " passed, " + failed + " failed")
process.exit(failed > 0 ? 1 : 0)
