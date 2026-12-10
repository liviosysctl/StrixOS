// Desktop 0, the desktop of the assistant, as the wallpaper shows it (Background): the wall of
// the design system Aperture (flake input strix-aperture, import Aperture) with the greeting of
// GLaDOS and a few plates on its grid. The bar of this desktop is the rail (Rail), in the first
// column of cells.
//
// The plates are examples, nothing stands behind them yet: this is the place, the assistant
// moves in later and then builds its own. What works already is what a plate can do: a task is
// ticked anywhere along its line, the plate with more to show grows where it stands while the
// others make room, smaller where they must, and the question on smoked glass opens its details
// as a popup over the dimmed room and goes when it is answered.
// The larger view of the facility is a wall of signs, one for every instance, with the pictograms
// of the networks it lives in and may reach.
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
                details.open = true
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
    readonly property var kept: [todos, today, cpu, memory, disk, facility, askPlate]
    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/strix/desk.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let places = {}
            try { places = JSON.parse(text()).plates || {} } catch (e) { return }
            for (const plate of root.kept) {
                const to = places[plate.name]
                const whole = Array.isArray(to) && to.length === 4 && to.every(Number.isInteger) && to[0] >= 1 && to[1] >= 0 && to[2] >= 1 && to[3] >= 1
                if (whole && !plate.held && to.join() !== [plate.cellX, plate.cellY, plate.cellW, plate.cellH].join()) plate.take(to)
            }
        }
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
            lines: [root.hour >= 5 && root.hour < 12 ? "Good morning." : root.hour >= 12 && root.hour < 18 ? "Good afternoon." : "Good evening.", "Nothing is connected yet."]
            date: Qt.formatDateTime(clock.date, "dddd, d MMMM")
            time: Qt.formatDateTime(clock.date, "HH:mm")
        }

        Plate {
            id: todos
            name: "todos"
            cellX: 1; cellY: 2; cellW: 3; cellH: 3
            index: "01"; title: "To-dos"; status: "Example"
            Entry { checkable: true; checked: true; text: "Water the plants" }
            Entry { checkable: true; text: "Answer the letter" }
            Entry { checkable: true; text: "Renew the library card" }
            Entry { checkable: true; text: "Tidy the desk" }
            Entry { checkable: true; text: "Back up the phone" }
            Rule {}
            Entry { quiet: true; text: "Due this week"; end: "2"; endCode: true }
        }
        Plate {
            id: today
            name: "today"
            cellX: 4; cellY: 2; cellW: 3; cellH: 2
            index: "02"; title: "Today"; status: "Now"; tone: "accent"
            Entry { code: "13:00"; text: "Class"; end: "until 16:30"; now: true }
            Entry { code: "17:00"; text: "Laundry" }
            Entry { code: "19:30"; text: "Training" }
        }
        Plate { id: cpu; name: "cpu"; cellX: 4; cellY: 4; cellW: 1; cellH: 1; Numeral { value: "17%"; unit: "CPU" } }
        Plate { id: memory; name: "memory"; cellX: 5; cellY: 4; cellW: 1; cellH: 1; Numeral { value: "7.4"; unit: "GiB" } }
        Plate { id: disk; name: "disk"; cellX: 6; cellY: 4; cellW: 1; cellH: 1; Numeral { value: "62%"; unit: "Disk" } }
        Plate {
            id: facility
            name: "facility"
            cellX: 7; cellY: 2; cellW: 4; cellH: 3
            index: "03"; title: "Facility"; status: "Online"; tone: "success"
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
                // Nobody answers yet: the field thinks for a moment and gives the keyboard back
                onAccepted: { thinking = true; thought.restart() }
                onDismissed: root.asking = false
                onTypingChanged: if (!typing) root.asking = false
                onTextChanged: Desks.wake()
                Timer { id: thought; interval: 2400; onTriggered: { ask.thinking = false; ask.text = ""; root.asking = false; ask.release() } }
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
            who: "GLaDOS asks for approval"
            title: "Deploy to git-01"
            code: "server-base, 3 commits"
            asks: true
            opens: details
            onGone: visible = false
            Pill { text: "Deny"; onGlass: true; onClicked: question.leave() }
            Pill { text: "Approve"; go: true; onClicked: question.leave() }
        }
        Plate {
            id: details
            origin: question
            openW: 12; openH: 7
            title: "Deploy to git-01"; status: "Waits for you"; tone: "go"
            note: "Three commits of server-base go to the instance below"

            // Either answer closes the popup; the glass it shrinks back to then goes
            function answer() {
                open = false
                answered.restart()
            }
            Timer { id: answered; interval: Ap.ms(Ap.durMove) + 60; onTriggered: question.leave() }

            more: Item {
                anchors.fill: parent
                readonly property var target: root.instances[1]

                Row {
                    width: parent.width
                    height: parent.height - Ap.control - Ap.space4
                    spacing: Ap.space5
                    // The instance it concerns, as on the wall of the facility
                    Sign {
                        width: 4 * Ap.cell - Ap.space2
                        height: parent.height
                        number: 2
                        total: root.instances.length
                        name: parent.parent.target.name
                        role: parent.parent.target.role
                        status: "Online"
                        tone: "success"
                        names: root.networks
                        lit: [parent.parent.target.net]
                        near: parent.parent.target.near
                        Entry { text: "Memory"; end: "1.6 of 4 GiB"; endCode: true; Meter { value: 0.4; width: 64 } }
                        Entry { text: "Runs"; end: "a41c9e2"; endCode: true }
                    }
                    Column {
                        width: (parent.width - 4 * Ap.cell + Ap.space2 - 2 * parent.spacing) / 2
                        Type { style: "label"; text: "Commits" }
                        Entry { code: "a41c9e2"; text: "Pin the base image" }
                        Entry { code: "7d03f1b"; text: "Add the backup timer" }
                        Entry { code: "e98a224"; text: "Raise the log limit" }
                        Item { width: 1; height: Ap.space4 }
                        Type { style: "label"; text: "From" }
                        Pair { label: "Repository"; value: "server-base"; code: true }
                        Pair { label: "Branch"; value: "main"; code: true }
                    }
                    Column {
                        width: (parent.width - 4 * Ap.cell + Ap.space2 - 2 * parent.spacing) / 2
                        Type { style: "label"; text: "After the deploy" }
                        Entry { checkable: true; option: true; checked: true; text: "Restart the service" }
                        Entry { checkable: true; option: true; checked: true; text: "Keep the old release for a day" }
                        Entry { checkable: true; option: true; text: "Tell me when it is done" }
                    }
                }
                Row {
                    anchors { right: parent.right; bottom: parent.bottom }
                    spacing: Ap.space3
                    Pill { text: "Deny"; onClicked: details.answer() }
                    Pill { text: "Approve"; go: true; onClicked: details.answer() }
                }
                Row {
                    anchors.bottom: parent.bottom
                    height: Ap.control
                    spacing: Ap.space2
                    Core { anchors.verticalCenter: parent.verticalCenter; size: 20; still: true }
                    Type { anchors.verticalCenter: parent.verticalCenter; style: "caption"; text: "GLaDOS asks for approval. An example: nothing is deployed."; color: Ap.textMuted }
                }
            }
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
