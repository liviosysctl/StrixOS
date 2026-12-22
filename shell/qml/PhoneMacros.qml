// The macro keys of the phone, in Settings › Phone: the keys the link service reads from
// macros.toml, each with what it does; a click opens it to change. The first change writes the
// owner's file in ~/.config/<id>/, starting from the distro's keys, and "Back to the distro's
// keys" removes it again. The service checks every key before it writes; a wrong one is named
// and nothing is written.
import QtQuick
import Strix

Column {
    id: root

    /// What the service lists: { own, keys: [{ app, title, symbol, kind, value, problem }] }
    property var listed: ({ own: false, keys: [] })
    /// The place of the key open for changing, -1 for none
    property int editing: -1
    property string problem: ""

    /// What a key does, as the file names it, and as Settings says it
    readonly property var kinds: ["keys", "run", "hypr"]
    readonly property var kindNames: ["Key stroke", "Command", "Hyprland"]

    spacing: Theme.space2

    function load() {
        root.editing = -1
        root.problem = ""
        PhoneLink.call("macros", {}, result => root.listed = result)
    }

    /// Writes `keys` in this order; the list comes back as the service read it
    function save(keys) {
        root.problem = ""
        PhoneLink.call("macros.save", { keys: keys }, result => {
            root.listed = result
            root.editing = -1
        })
    }

    function plain(key) {
        return { app: key.app, title: key.title, symbol: key.symbol, kind: key.kind, value: key.value }
    }

    function describe(key) {
        const where = key.app ? "In " + key.app : "Every window"
        // In words, not as code: the keys it sends, the program it starts, or that it acts on the
        // window or the desk ({id} in a command is the name of the distribution)
        const program = key.kind === "run" ? String(key.value).replace(/\{id\}/g, "strix").trim().split(/\s+/)[0] : ""
        const does = key.kind === "keys" ? "Presses " + key.value
            : key.kind === "run" ? "Starts " + program
            : "Acts on the window or the desk"
        return where + ": " + does.charAt(0).toLowerCase() + does.slice(1)
    }

    Connections {
        target: PhoneLink
        function onProblem(method, message) {
            if (method.indexOf("macros") === 0)
                root.problem = message
        }
    }

    // Its title is the one of the group it stands in, in Settings › Phone

    Label {
        width: parent.width
        wrapMode: Text.WordWrap
        textStyle: "caption"
        color: Theme.textMuted
        text: (root.listed.own ? "Your keys." : "The keys the distribution ships; a change here makes them yours.")
            + " The phone shows them under Remote › Macros, the keys of the app in front first."
    }

    Repeater {
        model: root.listed.keys
        Column {
            id: entry
            required property var modelData
            required property int index
            width: root.width
            spacing: Theme.space2

            ListRow {
                width: parent.width
                iconName: entry.modelData.symbol || "square"
                text: entry.modelData.title || "New key"
                detail: entry.modelData.problem ? entry.modelData.problem : root.describe(entry.modelData)
                selected: root.editing === entry.index
                onClicked: {
                    root.problem = ""
                    root.editing = root.editing === entry.index ? -1 : entry.index
                }
            }

            Loader {
                width: parent.width
                active: root.editing === entry.index
                visible: active
                sourceComponent: editor
                onLoaded: item.open(entry.modelData, entry.index)
            }
        }
    }

    Row {
        spacing: Theme.space2
        Button {
            iconName: "plus"
            text: "Add a key"
            enabled: PhoneLink.running && root.editing < 0
            onClicked: {
                const blank = { app: "", title: "", symbol: "", kind: "keys", value: "" }
                root.listed = Object.assign({}, root.listed, { keys: root.listed.keys.concat([blank]) })
                root.editing = root.listed.keys.length - 1
            }
        }
        Button {
            visible: root.listed.own
            variant: "quiet"
            text: "Back to the distribution's keys"
            onClicked: PhoneLink.call("macros.reset", {}, result => {
                root.listed = result
                root.editing = -1
            })
        }
    }

    Component {
        id: editor

        Column {
            id: form

            property int place: -1
            readonly property string kind: root.kinds[which.currentIndex]

            spacing: Theme.space3
            topPadding: Theme.space1
            bottomPadding: Theme.space3

            function open(key, place) {
                form.place = place
                title.text = key.title
                symbol.text = key.symbol
                app.text = key.app
                which.currentIndex = Math.max(0, root.kinds.indexOf(key.kind))
                value.text = key.value
                title.field.forceActiveFocus()
            }

            /// The keys with this one as the form says, at `to`; without it where `to` is -1
            function keys(to) {
                const all = root.listed.keys.map(root.plain)
                const mine = { app: app.text, title: title.text, symbol: symbol.text, kind: form.kind, value: value.text }
                all.splice(form.place, 1)
                if (to >= 0)
                    all.splice(to, 0, mine)
                return all
            }

            Row {
                width: parent.width
                spacing: Theme.space3
                TextField {
                    id: title
                    width: (parent.width - Theme.space3) / 2
                    label: "Title"
                    placeholderText: "Reload"
                    onAccepted: root.save(form.keys(form.place))
                }
                TextField {
                    id: symbol
                    width: (parent.width - Theme.space3) / 2
                    label: "Symbol"
                    iconName: Icons.path(symbol.text) ? symbol.text : "square"
                    placeholderText: "refresh-cw"
                    help: "A name of the design system's icons"
                }
            }

            TextField {
                id: app
                width: parent.width
                label: "Only in"
                placeholderText: "Every window"
                help: "Part of the app's window class, whatever the case: zen finds zen-beta"
            }

            Segmented {
                id: which
                model: root.kindNames
                onActivated: index => which.currentIndex = index
            }

            TextField {
                id: value
                width: parent.width
                label: root.kindNames[which.currentIndex]
                placeholderText: form.kind === "keys" ? "Ctrl Shift T" : form.kind === "run" ? "ghostty" : "hl.dsp.window.fullscreen()"
                help: form.kind === "keys" ? "Modifiers first, as on the cheat sheet: Ctrl, Shift, Alt, Super"
                    : form.kind === "run" ? "A command line; {id} stands for the distribution's id"
                    : "A dispatcher of Hyprland, starting with hl.dsp."
                onAccepted: root.save(form.keys(form.place))
            }

            Label {
                width: parent.width
                visible: root.problem !== ""
                wrapMode: Text.WordWrap
                textStyle: "caption"
                color: Theme.error
                text: root.problem
            }

            Row {
                spacing: Theme.space2
                Button {
                    variant: "primary"
                    text: "Save"
                    enabled: title.text.trim() !== "" && value.text.trim() !== ""
                    onClicked: root.save(form.keys(form.place))
                }
                Button {
                    iconName: "arrow-up"
                    text: "Move up"
                    enabled: form.place > 0
                    onClicked: root.save(form.keys(form.place - 1))
                }
                Button {
                    variant: "quiet"
                    text: "Delete"
                    onClicked: root.save(form.keys(-1))
                }
                Button {
                    variant: "quiet"
                    text: "Cancel"
                    onClicked: root.load()
                }
            }
        }
    }
}
