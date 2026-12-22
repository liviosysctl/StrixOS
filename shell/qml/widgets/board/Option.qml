// One option of a widget on its sheet: its name and the control for its type (Kinds).
import QtQuick
import Quickshell
import Strix
import qs.widgets.parts
import qs.widgets.read
import "../read/words.js" as Words

FocusScope {
    id: root

    required property var option
    /// The widget: its property of the option's key is the value
    property Item item: null
    signal kept(var value)

    readonly property var value: item ? item[option.key] : undefined
    readonly property bool line: option.type === "switch" || option.type === "number"

    implicitHeight: body.y + body.height
    /// Gives the keys to the field, if this option has one
    function take() {
        const c = control.item, f = c ? c.input || c.field : null
        if (!f) return false
        f.forceActiveFocus()
        return true
    }

    Label {
        id: name
        width: root.line ? parent.width - body.width - Theme.space3 : parent.width
        height: root.line ? Theme.control : implicitHeight
        text: root.option.name
        textStyle: root.line ? "body" : "caption"
        color: root.line ? Theme.text : Theme.textMuted
        elide: Text.ElideRight
    }
    Column {
        id: body
        anchors.right: parent.right
        y: root.line ? 0 : name.height + Theme.space1
        width: root.line ? implicitWidth : parent.width
        spacing: Theme.space2
        Loader {
            id: control
            focus: true
            width: root.line ? implicitWidth : root.option.type === "choice" ? Math.min(implicitWidth, parent.width) : parent.width
            sourceComponent: root.item === null ? null : ({ "switch": toggle, text: text, choice: choice, number: number, date: date, zone: zone, zones: zones, place: place, disk: disk, path: path, apps: apps })[root.option.type]
        }
        Label {
            visible: !!root.option.hint && root.option.type !== "text"
            width: root.line ? Math.min(implicitWidth, 200) : parent.width
            wrapMode: Text.Wrap
            text: root.option.hint || ""
            textStyle: "caption"
            color: Theme.textMuted
        }
    }

    Component {
        id: toggle
        Item {
            implicitWidth: knob.implicitWidth
            implicitHeight: Theme.control
            Switch { id: knob; anchors.verticalCenter: parent.verticalCenter; checked: root.value === true; onToggled: root.kept(checked); Accessible.name: root.option.name }
        }
    }
    Component {
        id: text
        TextField {
            focus: true
            placeholderText: root.option.hint || ""
            Component.onCompleted: text = root.value || ""
            onTextChanged: if (text !== (root.value || "")) root.kept(text === "" ? undefined : text)
        }
    }
    Component {
        id: choice
        Segmented {
            model: root.option.choices.map(c => c[1])
            currentIndex: Math.max(0, root.option.choices.findIndex(c => c[0] === root.value))
            onActivated: index => root.kept(root.option.choices[index][0])
        }
    }
    Component {
        id: number
        Row {
            readonly property var o: root.option
            function step(n) { root.kept(Math.max(o.min, Math.min(o.max, root.value + n * o.step))) }
            IconButton { iconName: "minus"; enabled: root.value > parent.o.min; Accessible.name: "Less"; onClicked: parent.step(-1) }
            Label { width: 56; height: Theme.control; horizontalAlignment: Text.AlignHCenter; text: root.value + (parent.o.unit ? " " + parent.o.unit : "") }
            IconButton { iconName: "plus"; enabled: root.value < parent.o.max; Accessible.name: "More"; onClicked: parent.step(1) }
        }
    }
    // A date as one types it: 24.12.2026, 24.12. (the next one) or 2026-12-24
    Component {
        id: date
        TextField {
            focus: true
            placeholderText: "24.12.2026"
            function parse(t) {
                const now = new Date()
                let m = /^\s*(\d{4})-(\d{1,2})-(\d{1,2})\s*$/.exec(t), y, mo, d
                if (m) { y = +m[1]; mo = +m[2]; d = +m[3] }
                else {
                    m = /^\s*(\d{1,2})\.\s*(\d{1,2})\.?\s*(\d{4})?\s*$/.exec(t)
                    if (!m) return ""
                    d = +m[1]; mo = +m[2]
                    y = m[3] ? +m[3] : new Date(now.getFullYear(), mo - 1, d) < new Date(now.getFullYear(), now.getMonth(), now.getDate()) ? now.getFullYear() + 1 : now.getFullYear()
                }
                const day = new Date(y, mo - 1, d)
                return day.getMonth() === mo - 1 && day.getDate() === d ? y + "-" + String(mo).padStart(2, "0") + "-" + String(d).padStart(2, "0") : ""
            }
            Component.onCompleted: { const m = /^(\d+)-(\d+)-(\d+)$/.exec(root.value || ""); if (m) text = Number(m[3]) + "." + Number(m[2]) + "." + m[1] }
            onTextChanged: {
                const day = parse(text)
                error = text.trim() === "" || day !== "" ? "" : "Day, month and year, as 24.12.2026"
                if (day !== "" && day !== root.value) root.kept(day)
                else if (text.trim() === "" && root.value) root.kept(undefined)
            }
        }
    }

    // One zone: here, or a city of the time zone database
    Component {
        id: zone
        Finder {
            Use { of: Zones }
            placeholder: "Search a city"
            rows: (text.trim() === "" ? [{ zone: "", text: "Here", detail: Zones.city(Zones.here), on: !root.value }].concat(root.value ? [{ zone: root.value, text: Zones.city(root.value), on: true }] : [])
                : Zones.find(text, 5).map(p => ({ zone: p.zone, text: p.city, detail: p.area, on: p.zone === root.value })))
            empty: "No city by this name; try the capital."
            onTaken: row => { root.kept(row.zone === "" ? undefined : row.zone); text = "" }
        }
    }
    Component {
        id: zones
        Finder {
            Use { of: Zones }
            readonly property var chosen: root.value || []
            placeholder: "Add a city"
            rows: text.trim() === "" ? chosen.map(z => ({ zone: z, text: Zones.city(z), detail: "Take off" }))
                : Zones.find(text, 5).filter(p => !chosen.includes(p.zone)).map(p => ({ zone: p.zone, text: p.city, detail: p.area }))
            empty: text.trim() === "" ? "Type a city to add it." : "No city by this name; try the capital."
            onTaken: row => {
                root.kept(chosen.includes(row.zone) ? chosen.filter(z => z !== row.zone) : chosen.concat([row.zone]).slice(-8))
                text = ""
            }
        }
    }
    // A place for the weather: a name is asked for only when Enter is pressed
    Component {
        id: place
        Finder {
            id: finder
            property var hits: null
            property bool asking: false
            property bool failed: false
            Use { of: Weather }
            placeholder: root.value && root.value.name ? root.value.name : "A town, then Enter"
            rows: hits || []
            empty: asking ? "Looking for it" : failed ? "Open-Meteo does not answer. Is the network there?" : hits !== null ? "No place by this name." : ""
            onTextChanged: { hits = null; failed = false }
            onAsked: {
                if (text.trim() === "" || asking || hits !== null) return
                asking = true
                Weather.search(text, r => {
                    finder.asking = false
                    finder.failed = r === null
                    finder.hits = r ? r.map(p => ({ text: p.name, detail: p.area, place: { name: p.name, lat: Math.round(p.lat * 10) / 10, lon: Math.round(p.lon * 10) / 10 } })) : []
                })
            }
            onTaken: row => { root.kept(row.place); text = ""; hits = null }
        }
    }
    Component {
        id: disk
        Column {
            id: disks
            Use { of: Disks }
            Repeater {
                model: [{ path: "", name: "All disks", free: NaN }].concat(Disks.list)
                Line {
                    row: ({ text: modelData.name, detail: isNaN(modelData.free) ? "" : Words.size(modelData.free) + " free", on: (root.value || "") === modelData.path })
                    onPressed: root.kept(modelData.path === "" ? undefined : modelData.path)
                }
            }
        }
    }
    // A file or a folder, by its path; what is wrong with it the widget itself says
    Component {
        id: path
        TextField {
            focus: true
            placeholderText: "~/Pictures"
            help: "A picture, or a folder with some"
            Component.onCompleted: text = root.value || ""
            onAccepted: root.kept(text.trim() === "" ? undefined : text.trim())
            field.onActiveFocusChanged: if (!field.activeFocus && text !== (root.value || "")) accepted()
        }
    }
    Component {
        id: apps
        Finder {
            readonly property var chosen: root.item ? root.item.chosen : []
            placeholder: "Add an app"
            rows: text.trim() === "" ? chosen.map(e => ({ id: e.id, text: e.name, detail: "Take off" }))
                : DesktopEntries.applications.values.filter(e => !e.noDisplay && e.name.toLowerCase().includes(text.trim().toLowerCase()) && !chosen.some(c => c.id === e.id))
                    .sort((a, b) => a.name.length - b.name.length).slice(0, 5).map(e => ({ id: e.id, text: e.name, detail: e.genericName || "" }))
            empty: text.trim() === "" ? "Type the name of an app to add it." : "No app by this name."
            onTaken: row => {
                const ids = chosen.map(e => e.id)
                root.kept(ids.includes(row.id) ? ids.filter(i => i !== row.id) : ids.concat([row.id]).slice(-16))
                text = ""
            }
        }
    }
}
