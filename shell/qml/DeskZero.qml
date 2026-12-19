// Desktop 0, the desktop of the assistant, as the wallpaper shows it (Background): the wall of
// the design system Aperture (flake input strix-aperture, import Aperture) with the greeting of
// GLaDOS and a few plates on its grid. The bar of this desktop is the rail (Rail), in the first
// column of cells.
//
// GLaDOS lives here (through strix-assistant, the service of the session): the greeting says
// what is open, the to-dos and today's appointments come from the backend of the Strix app (a
// tick closes a to-do), the processor, memory and disk are this machine's, and the field asks
// GLaDOS: her answer speaks from the smoked glass, and what she may not do on her own waits
// there as a question. The board is hers: the plates she puts there (board_put: a to-do list,
// the next days, one item, a search, the staff's messages, a text) come in with "GLaDOS put a
// plate" and a way back. Signed out, the greeting says how to sign in.
// The facility is still an example (the homelab part, roadmap no. 12): a wall of signs, one
// for every instance, with the pictograms of the networks it lives in and may reach.
//
// The desk is the person's to arrange: a plate is dragged by its head and pulled at its corner,
// and where it is let go it stays, also after a restart (~/.config/strix/desk.json).
//
// When the desktop comes to the front, the wall comes forward in one wave from the rail
// (Desk.arrive), and the greeting, the plates and the smoked glass come with it.
//
// While the desk has the keyboard (the pointer is on it and no window is), its keys are plain:
// what is typed goes to the field of the assistant, the arrows and Tab walk the plates and their
// rows, Return opens, Space ticks, Escape closes. The keys of this desktop that work whatever
// has the keyboard (Super Alt and a key, Desks) come here too: the key stands on the desk for a
// moment (Chord) and does what it says. Super Alt Space gives the field the keyboard, Super Alt
// and a number opens the plate with that number or points at it, Super Alt Escape closes it,
// Super Alt Return opens the waiting question, Super Alt R lets everything arrive again. The key
// that closes a window closes the open plate when no window is in front. A key the assistant
// added says so, with a way back.
import QtQuick
import Quickshell
import Quickshell.Io
import Strix
import Strix.Shell
import Aperture

Item {
    id: root

    /// This screen shows Desktop 0
    property bool active: false
    /// The field has the keyboard: the screen's layer takes it (Background)
    readonly property bool typing: root.active && (ask.typing || root.asking)
    property bool asking: false

    readonly property var numbered: [todos, today, facility]

    function act(key) {
        switch (key.act) {
        case "ask":
            chord.show(key.keys, key.title)
            askPlate.nudge()
            root.asking = true
            ask.take()
            if (key.arg !== "") {
                ask.text = key.arg
                ask.accepted(key.arg)
            }
            break
        case "open": {
            const plate = root.numbered[parseInt(key.arg) - 1]
            if (!plate) {
                chord.show(key.keys, "No plate " + (key.arg.length < 2 ? "0" : "") + key.arg, true)
                break
            }
            chord.show(key.keys, plate.expandable ? "Open " + plate.title : plate.title)
            if (plate.expandable) plate.open = true
            else {
                desk.close()
                plate.nudge()
            }
            break
        }
        // The key that closes a window, with no window in front: it closes what is open here,
        // and says nothing where nothing is
        case "close":
            if (desk.openPlate) {
                chord.show(key.keys, "Close " + desk.openPlate.title)
                desk.close()
            } else if (root.typing) {
                ask.dismissed()
            }
            break
        case "back":
            if (desk.openPlate) {
                chord.show(key.keys, key.title)
                desk.close()
            } else if (root.typing) {
                chord.show(key.keys, key.title)
                ask.dismissed()
            } else {
                chord.show(key.keys, "Nothing is open", true)
            }
            break
        case "question":
            if (question.visible && question.shown > 0) {
                chord.show(key.keys, key.title)
                root.decide(true)
            } else {
                chord.show(key.keys, "No question waits", true)
            }
            break
        case "replay":
            chord.show(key.keys, key.title)
            desk.arrive()
            break
        default:
            chord.show(key.keys, key.title)
        }
    }

    Connections {
        target: Desks
        function onPressed(key) {
            Desks.wake()
            if (root.active) root.act(key)
        }
        function onAdded(key) {
            added.key = key
            added.visible = true
            added.come()
            leaveTimer.restart()
        }
    }

    // ---------------------------------------------------------------- What GLaDOS knows
    Backend {
        id: assistant
        service: "assistant"
        onFailed: (method, message) => {
            if (method === "status") root.signedIn = false
            else if (method === "chat" || method === "confirm") root.answered({ reply: "That did not work: " + message })
        }
    }
    property bool signedIn: false
    property var openTodos: []
    property var todayEvents: []
    property int staffOpen: 0
    property var plates: []
    /// The plates already seen, so only a new one of GLaDOS says so
    property var seenPlates: null
    property string conversation: ""
    property var pending: []

    function load() {
        assistant.call("status", {}, r => {
            root.signedIn = !!(r && r.signed_in)
            if (!root.signedIn) return
            assistant.call("items", { kind: "todo", status: "open", limit: 50 }, list => root.openTodos = list || [])
            const from = new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate())
            const to = new Date(from.getTime() + 24 * 3600 * 1000)
            assistant.call("calendar", { from: from.toISOString(), to: to.toISOString() }, list =>
                root.todayEvents = (list || []).filter(i => i.kind === "event").sort((a, b) => (a.starts_at || "").localeCompare(b.starts_at || "")))
            assistant.call("messages", { limit: 50 }, list => root.staffOpen = (list || []).filter(m => !m.acked_at).length)
            assistant.call("board", {}, list => root.boardArrived(list || []))
        })
    }
    function boardArrived(list) {
        if (root.seenPlates !== null) {
            const fresh = list.filter(p => root.seenPlates.indexOf(p.id) < 0 && p.created_by === "glados")
            if (fresh.length > 0) {
                placed.plate = fresh[fresh.length - 1]
                placed.visible = true
                placed.come()
                placedTimer.restart()
            }
        }
        root.seenPlates = list.map(p => p.id)
        root.plates = list
    }
    function tick(item) {
        root.openTodos = root.openTodos.filter(t => t.key !== item.key)
        assistant.call("item_update", { key: item.key, status: "done" }, () => {})
    }
    function say(text) {
        if (!root.signedIn) {
            root.answered({ reply: "Sign in first: Super A opens the sidebar, and it shows the code." })
            return
        }
        ask.thinking = true
        const params = { text: text }
        if (root.conversation !== "") params.conversation = root.conversation
        assistant.call("chat", params, r => root.answered(r))
    }
    function answered(r) {
        ask.thinking = false
        ask.text = ""
        root.asking = false
        ask.release()
        if (r.conversation) root.conversation = r.conversation
        root.pending = r.pending || []
        const said = (r.reply || "").replace(/\*\*|`/g, "")
        reply.voice = said.length > 420 ? said.slice(0, 417) + " …" : said
        reply.visible = said !== ""
        if (reply.visible) { reply.come(); replyTimer.restart() }
        if (root.pending.length > 0) { question.visible = true; question.come() }
        // What she did may have changed the plates
        root.load()
    }
    function decide(approve) {
        question.leave()
        root.pending = []
        ask.thinking = true
        assistant.call("confirm", { conversation: root.conversation, approve: approve }, r => root.answered(r))
    }
    Timer { interval: 60000; running: root.active; repeat: true; triggeredOnStart: true; onTriggered: root.load() }

    // This machine: processor and memory from /proc, the disk of the home folder from df
    property real cpuShare: 0
    property var cpuLast: null
    property real memUsed: 0
    property real diskShare: 0
    FileView { id: stat; path: "/proc/stat"; printErrors: false }
    FileView { id: meminfo; path: "/proc/meminfo"; printErrors: false }
    Timer {
        interval: 3000
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stat.reload()
            meminfo.reload()
            const cpu = (stat.text().split("\n")[0] || "").trim().split(/\s+/).slice(1).map(Number)
            if (cpu.length >= 5) {
                const idle = cpu[3] + cpu[4], total = cpu.reduce((a, b) => a + b, 0)
                if (root.cpuLast && total > root.cpuLast.total) root.cpuShare = Math.max(0, 1 - (idle - root.cpuLast.idle) / (total - root.cpuLast.total))
                root.cpuLast = { idle: idle, total: total }
            }
            const mem = {}
            for (const line of meminfo.text().split("\n")) {
                const m = line.match(/^(\w+):\s+(\d+)/)
                if (m) mem[m[1]] = Number(m[2]) * 1024
            }
            if (mem.MemTotal) root.memUsed = mem.MemTotal - (mem.MemAvailable || 0)
            if (!df.running) df.running = true
        }
    }
    Process {
        id: df
        command: ["df", "--output=pcent", Quickshell.env("HOME")]
        stdout: StdioCollector { onStreamFinished: { const n = parseInt((text.split("\n")[1] || "").trim()); if (!isNaN(n)) root.diskShare = n / 100 } }
    }

    function when(iso) { return iso ? Qt.formatDateTime(new Date(iso), "HH:mm") : "" }
    readonly property string summary: {
        if (!root.signedIn) return "Not signed in. Super A opens the sidebar for that."
        const parts = []
        parts.push(root.openTodos.length === 0 ? "No to-do is open" : root.openTodos.length + (root.openTodos.length === 1 ? " to-do is open" : " to-dos are open"))
        parts.push(root.todayEvents.length === 0 ? "nothing in the calendar today" : root.todayEvents.length + (root.todayEvents.length === 1 ? " appointment today" : " appointments today"))
        if (root.staffOpen > 0) parts.push(root.staffOpen + " from the staff")
        return parts.join(", ") + "."
    }

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property int hour: clock.date.getHours()

    // The design system of this desktop moves as little as the rest of the shell does, and only
    // while someone uses it (Desks.resting): not while the assistant is asked or thinks
    Binding { target: Ap; property: "reducedMotion"; value: Theme.reducedMotion }
    Binding { target: Ap; property: "resting"; value: Desks.resting && !root.typing && !ask.thinking }
    // The pointer on the desk and every key of it wake it
    Connections {
        target: desk.pointer
        function onXChanged() { Desks.wake() }
        function onYChanged() { Desks.wake() }
    }

    onActiveChanged: {
        if (active) desk.arrive()
        else {
            root.asking = false
            ask.release()
        }
    }
    Component.onCompleted: if (active) desk.arrive()

    // Where the person put the plates: read when the shell starts and when another screen wrote it
    readonly property var fixed: [todos, today, cpu, memory, disk, facility, askPlate]
    readonly property var kept: {
        const all = root.fixed.slice()
        for (let i = 0; i < boardPlates.count; i++) {
            const plate = boardPlates.itemAt(i)
            if (plate) all.push(plate)
        }
        return all
    }
    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/desk.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { root.places = JSON.parse(text()).plates || {} } catch (e) { return }
            for (const plate of root.kept) root.restore(plate)
        }
    }
    property var places: ({})
    function restore(plate) {
        const to = root.places[plate.name]
        const whole = Array.isArray(to) && to.length === 4 && to.every(Number.isInteger) && to[0] >= 1 && to[1] >= 0 && to[2] >= 1 && to[3] >= 1
        if (whole && !plate.held && to.join() !== [plate.cellX, plate.cellY, plate.cellW, plate.cellH].join()) plate.take(to)
    }
    function keep() {
        const places = {}
        for (const plate of root.kept) places[plate.name] = [plate.cellX, plate.cellY, plate.cellW, plate.cellH]
        store.setText(JSON.stringify({ plates: places }, null, 2) + "\n")
    }

    Desk {
        id: desk
        anchors.fill: parent
        focus: true
        field: ask
        // One plate is let go and several may have stepped aside: written once
        onArranged: keeping.restart()
        Timer { id: keeping; interval: 200; onTriggered: root.keep() }

        Greeting {
            cellX: 1
            lines: [root.hour >= 5 && root.hour < 12 ? "Good morning." : root.hour >= 12 && root.hour < 18 ? "Good afternoon." : "Good evening.", root.summary]
            date: Qt.formatDateTime(clock.date, "dddd, d MMMM")
            time: Qt.formatDateTime(clock.date, "HH:mm")
        }

        Plate {
            id: todos
            name: "todos"
            cellX: 1; cellY: 2; cellW: 3; cellH: 3
            index: "01"; title: "To-dos"; status: root.signedIn ? root.openTodos.length + " open" : "Signed out"
            Repeater {
                model: root.openTodos.slice(0, 5)
                Entry {
                    required property var modelData
                    checkable: true
                    text: modelData.title
                    end: modelData.due ? Qt.formatDateTime(new Date(modelData.due), "d MMM") : ""
                    endCode: true
                    onToggled: checked => { if (checked) root.tick(modelData) }
                }
            }
            Entry { visible: root.signedIn && root.openTodos.length === 0; quiet: true; text: "Nothing open." }
            Rule {}
            Entry {
                quiet: true
                text: "Due this week"
                endCode: true
                end: {
                    const week = clock.date.getTime() + 7 * 24 * 3600 * 1000
                    return String(root.openTodos.filter(t => t.due && new Date(t.due).getTime() <= week).length)
                }
            }
        }
        Plate {
            id: today
            name: "today"
            cellX: 4; cellY: 2; cellW: 3; cellH: 2
            index: "02"; title: "Today"; status: Qt.formatDateTime(clock.date, "ddd d"); tone: "accent"
            Repeater {
                model: root.todayEvents.slice(0, 4)
                Entry {
                    required property var modelData
                    code: modelData.all_day ? "all day" : root.when(modelData.starts_at)
                    text: modelData.title
                    end: modelData.ends_at && !modelData.all_day ? "until " + root.when(modelData.ends_at) : ""
                    now: !modelData.all_day && new Date(modelData.starts_at) <= clock.date && (!modelData.ends_at || new Date(modelData.ends_at) > clock.date)
                }
            }
            Entry { visible: root.todayEvents.length === 0; quiet: true; text: root.signedIn ? "Nothing in the calendar." : "Sign in to see the calendar." }
        }
        Plate { id: cpu; name: "cpu"; cellX: 4; cellY: 4; cellW: 1; cellH: 1; Numeral { value: Math.round(root.cpuShare * 100) + "%"; unit: "CPU" } }
        Plate { id: memory; name: "memory"; cellX: 5; cellY: 4; cellW: 1; cellH: 1; Numeral { value: (root.memUsed / 1073741824).toFixed(1); unit: "GiB" } }
        Plate { id: disk; name: "disk"; cellX: 6; cellY: 4; cellW: 1; cellH: 1; Numeral { value: Math.round(root.diskShare * 100) + "%"; unit: "Disk" } }
        Plate {
            id: facility
            name: "facility"
            cellX: 7; cellY: 2; cellW: 4; cellH: 3
            index: "03"; title: "Facility"; status: "Example"; tone: "success"
            // Four signs beside each other, two rows of them, and the networks over them
            openW: 13; openH: 10

            Item {
                width: parent.width
                height: 60
                Type { id: count; y: 4; style: "figure"; text: root.instances.length < 10 ? "0" + root.instances.length : root.instances.length }
                Column {
                    x: count.width + Ap.space3
                    anchors.verticalCenter: parent.verticalCenter
                    Type { style: "label"; text: "instances run" }
                    Type { style: "caption"; text: "in " + root.homes.length + " of " + root.networks.length + " networks"; color: Ap.textMuted }
                }
            }
            Entry { running: true; tone: "go"; text: "ci-01 builds"; Lamps { count: 4; step: 2 } }
            Rule {}
            Item { width: 1; height: 2 }
            PictogramRow { size: 24; names: root.networks; lit: root.homes }

            more: Item {
                id: signs
                anchors.fill: parent

                /// The signs rise one after the other when the plate opens
                property real rise: facility.open ? 1 : 0
                Behavior on rise { enabled: facility.open; NumberAnimation { duration: Ap.ms(900) } }

                // The networks, each with its pictogram: the legend of the rows on the signs
                Row {
                    id: legend
                    width: parent.width
                    Repeater {
                        model: root.networks
                        Row {
                            id: network
                            required property string modelData
                            width: legend.width / root.networks.length
                            spacing: Ap.space1 + 2
                            Pictogram { anchors.verticalCenter: parent.verticalCenter; size: 20; name: network.modelData; lamp: root.homes.indexOf(network.modelData) >= 0 ? "lit" : "off" }
                            Type { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 20 - parent.spacing; style: "caption"; text: network.modelData; color: Ap.textMuted }
                        }
                    }
                }

                Grid {
                    id: wall
                    y: legend.height + Ap.space4
                    width: parent.width
                    height: parent.height - y - foot.height - Ap.space4
                    columns: 4
                    spacing: Ap.space4
                    Repeater {
                        model: root.instances
                        Sign {
                            id: sign
                            required property var modelData
                            required property int index
                            width: (wall.width - 3 * wall.spacing) / 4
                            height: (wall.height - wall.spacing) / 2
                            number: index + 1
                            total: root.instances.length
                            name: modelData.name
                            role: modelData.role
                            status: modelData.builds ? "Building" : "Online"
                            tone: modelData.builds ? "go" : "success"
                            running: !!modelData.builds
                            names: root.networks
                            lit: [modelData.net]
                            near: modelData.near
                            shown: Math.max(0, Math.min(1, signs.rise * 3.2 - index * 0.28))
                            Entry { text: "Memory"; end: sign.modelData.mem.toFixed(1) + " GiB"; endCode: true; endWidth: 46; Meter { value: sign.modelData.mem / sign.modelData.of; width: 44; filled: sign.shown } }
                            Entry { text: "Processor"; end: Math.round(sign.modelData.cpu * 100) + " %"; endCode: true; endWidth: 46; Meter { value: sign.modelData.cpu; width: 44; filled: sign.shown } }
                            Entry { text: "Disk"; end: Math.round(sign.modelData.disk * 100) + " %"; endCode: true; endWidth: 46; Meter { value: sign.modelData.disk; width: 44; filled: sign.shown } }
                        }
                    }
                }

                Item {
                    id: foot
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 22
                    Type { anchors.verticalCenter: parent.verticalCenter; style: "caption"; text: root.instances.length + " instances in " + root.homes.length + " networks. An example: no host is asked yet"; color: Ap.textMuted }
                    Row {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: Ap.space4
                        Repeater {
                            model: [["lit", "Lives there"], ["near", "May reach it"], ["off", "No way there"]]
                            Row {
                                id: key
                                required property var modelData
                                spacing: Ap.space2
                                Pictogram { anchors.verticalCenter: parent.verticalCenter; size: 18; name: "core"; lamp: key.modelData[0] }
                                Type { anchors.verticalCenter: parent.verticalCenter; style: "caption"; text: key.modelData[1]; color: Ap.textMuted }
                            }
                        }
                    }
                }
            }
        }
        Plate {
            id: askPlate
            name: "ask"
            cellX: 1; cellY: 5; cellW: 6; cellH: 1
            Field {
                id: ask
                width: parent.width
                placeholder: "Ask GLaDOS"
                symbol: "corner-down-left"
                onAccepted: text => { if (text.trim() !== "" && !thinking) root.say(text.trim()) }
                onDismissed: root.asking = false
                onTypingChanged: if (!typing) root.asking = false
                onTextChanged: Desks.wake()
            }
        }

        // The board: GLaDOS's plates, below the others; where Livio puts them they stay (desk.json)
        Repeater {
            id: boardPlates
            model: root.plates
            BoardPlate {
                required property var modelData
                required property int index
                plate: modelData
                backend: assistant
                active: root.active
                cellX: 1 + (index % 4) * 3
                cellY: 6 + Math.floor(index / 4) * 2
                Component.onCompleted: root.restore(this)
            }
        }

        // The key that was pressed, for a moment above the field
        Chord {
            id: chord
            x: (desk.width - width) / 2
            y: desk.height - height - Ap.space5
        }

        // A key the assistant added: what it is, and the way back
        SmokedGlass {
            id: added
            property var key: ({ keys: "", title: "", name: "" })
            visible: false
            shown: 0
            y: Ap.space3 + (question.visible ? question.height + Ap.space3 : 0)
            who: "GLaDOS added a key"
            title: key.title
            code: key.keys
            onGone: visible = false
            Timer { id: leaveTimer; interval: 12000; onTriggered: added.leave() }
            Pill { text: "Undo"; onGlass: true; onClicked: { Desks.undo(added.key); added.leave() } }
            Pill { text: "Keep"; go: true; onClicked: added.leave() }
        }

        SmokedGlass {
            id: question
            visible: false
            who: "GLaDOS asks for approval"
            title: root.pending.map(p => p.summary).join("; ")
            asks: true
            onGone: visible = false
            Pill { text: "Deny"; onGlass: true; onClicked: root.decide(false) }
            Pill { text: "Approve"; go: true; onClicked: root.decide(true) }
        }

        // Her answer, for a while
        SmokedGlass {
            id: reply
            visible: false
            y: Ap.space3 + (question.visible ? question.height + Ap.space3 : 0)
            who: "GLaDOS"
            speaking: ask.thinking
            onGone: visible = false
            Timer { id: replyTimer; interval: 30000; onTriggered: reply.leave() }
            Pill { text: "Thanks"; onGlass: true; onClicked: reply.leave() }
        }

        // A plate GLaDOS put on the board, and the way back
        SmokedGlass {
            id: placed
            property var plate: null
            visible: false
            y: Ap.space3 + (question.visible ? question.height + Ap.space3 : 0)
            who: "GLaDOS put a plate"
            title: plate ? plate.title : ""
            code: plate ? plate.kind : ""
            onGone: visible = false
            Timer { id: placedTimer; interval: 12000; onTriggered: placed.leave() }
            Pill {
                text: "Undo"
                onGlass: true
                onClicked: {
                    if (placed.plate) assistant.call("board_remove", { id: placed.plate.id }, () => root.load())
                    placed.leave()
                }
            }
            Pill { text: "Keep"; go: true; onClicked: placed.leave() }
        }
    }

    /// The networks of the example in their order, each with a pictogram of its name
    readonly property var networks: ["management", "clients", "development", "media", "aperture", "core", "monitoring", "dmz"]
    /// The instances of the example: the network each lives in, the ones it may reach, its share
    /// of the processor, its memory in GiB and the share of its disk that is full
    readonly property var instances: [
        { name: "hv-01", role: "Runs the others", net: "management", near: [], cpu: 0.17, mem: 7.4, of: 32, disk: 0.62 },
        { name: "git-01", role: "Repositories", net: "development", near: ["core"], cpu: 0.06, mem: 1.6, of: 4, disk: 0.34 },
        { name: "ci-01", role: "Builds and tests", net: "development", near: ["core"], cpu: 0.62, mem: 4.5, of: 8, builds: true, disk: 0.71 },
        { name: "media-01", role: "Films and series", net: "media", near: ["core"], cpu: 0.09, mem: 2.8, of: 4, disk: 0.83 },
        { name: "bot-01", role: "The assistant", net: "aperture", near: ["development", "core", "monitoring"], cpu: 0.12, mem: 0.9, of: 2, disk: 0.21 },
        { name: "prx-01", role: "Way in to every service", net: "core", near: ["development", "media", "aperture", "monitoring"], cpu: 0.04, mem: 0.3, of: 1, disk: 0.12 },
        { name: "mon-01", role: "Watches the rest", net: "monitoring", near: ["management", "development", "media", "aperture", "core", "dmz"], cpu: 0.11, mem: 1.3, of: 2, disk: 0.48 },
        { name: "mcp-01", role: "The one door to outside", net: "dmz", near: ["development"], cpu: 0.02, mem: 0.2, of: 1, disk: 0.09 }
    ]
    /// The networks an instance lives in
    readonly property var homes: networks.filter(n => instances.some(i => i.net === n))
}
