// Desktop 0, the desktop of the assistant, as the wallpaper shows it (Background): the wall of
// the design system Aperture (flake input strix-aperture, import Aperture) with the greeting of
// GLaDOS and a few plates on its grid. The bar of this desktop is the rail (Rail), in the first
// column of cells.
//
// The plates are examples, nothing stands behind them yet: this is the place, the assistant
// moves in later and then builds its own. What works already is what a plate can do: a task is
// ticked, the plate with more to show opens to the size of a window, the question on smoked
// glass opens its details and goes when it is answered. The window of the facility is a wall of
// signs, one for every instance, with the pictograms of the networks it lives in and may reach.
//
// When the desktop comes to the front, everything on it arrives in turn (Desk.arrive): the
// lights flicker on, the lens opens, the greeting writes itself, the plates rise one after the
// other, the smoked glass slips in last.
//
// The keys of this desktop (Super Alt and a key, Desks) come here: the key stands on the desk for
// a moment (Chord) and does what it says. Super Alt Space gives the field the keyboard, Super Alt
// and a number opens the plate with that number or points at it, Super Alt Escape closes it,
// Super Alt Return opens the waiting question, Super Alt R lets everything arrive again. A key
// the assistant added says so, with a way back.
import QtQuick
import Quickshell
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
                if (desk.openPlate) desk.openPlate.open = false
                plate.nudge()
            }
            break
        }
        case "back":
            if (desk.openPlate) {
                chord.show(key.keys, key.title)
                desk.openPlate.open = false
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

    Desk {
        id: desk
        anchors.fill: parent

        Greeting {
            cellX: 1
            lines: [root.hour >= 5 && root.hour < 12 ? "Good morning." : root.hour >= 12 && root.hour < 18 ? "Good afternoon." : "Good evening.", "Nothing is connected yet."]
            date: Qt.formatDateTime(clock.date, "dddd, d MMMM")
            time: Qt.formatDateTime(clock.date, "HH:mm")
        }

        Plate {
            id: todos
            cellX: 1; cellY: 2; cellW: 3; cellH: 3; turn: 0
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
            cellX: 4; cellY: 2; cellW: 3; cellH: 2; turn: 1
            index: "02"; title: "Today"; status: "Now"; tone: "accent"
            Entry { code: "13:00"; text: "Class"; end: "until 16:30"; now: true }
            Entry { code: "17:00"; text: "Laundry" }
            Entry { code: "19:30"; text: "Training" }
        }
        Plate { cellX: 4; cellY: 4; cellW: 1; cellH: 1; turn: 2; Numeral { value: "17%"; unit: "CPU" } }
        Plate { cellX: 5; cellY: 4; cellW: 1; cellH: 1; turn: 3; Numeral { value: "7.4"; unit: "GiB" } }
        Plate { cellX: 6; cellY: 4; cellW: 1; cellH: 1; turn: 4; Numeral { value: "62%"; unit: "Disk" } }
        Plate {
            id: facility
            cellX: 7; cellY: 2; cellW: 4; cellH: 3; turn: 5
            index: "03"; title: "Facility"; status: "Online"; tone: "success"
            note: root.instances.length + " instances in " + root.homes.length + " networks"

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

                /// The signs rise one after the other when the window opens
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
                            readonly property int lives: root.instances.filter(i => i.net === modelData).length
                            width: legend.width / root.networks.length
                            spacing: Ap.space2
                            Pictogram { anchors.verticalCenter: parent.verticalCenter; size: 30; name: network.modelData; lamp: network.lives > 0 ? "lit" : "off" }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                Row {
                                    spacing: Ap.space1 + 2
                                    Type { style: "code"; lineHeight: 18; text: root.networkIds[network.modelData]; color: Ap.textFaint }
                                    Type { style: "label"; lineHeight: 18; text: network.modelData }
                                }
                                Type { style: "caption"; text: network.lives === 0 ? "No instance" : network.lives === 1 ? "1 instance" : network.lives + " instances"; color: Ap.textMuted }
                            }
                        }
                    }
                }

                Grid {
                    id: wall
                    y: legend.height + Ap.space5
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
                            Entry { text: "Memory"; end: sign.modelData.mem.toFixed(1) + " of " + sign.modelData.of + " GiB"; endCode: true; endWidth: 92; Meter { value: sign.modelData.mem / sign.modelData.of; width: 88; filled: sign.shown } }
                            Entry { text: "Processor"; end: Math.round(sign.modelData.cpu * 100) + " %"; endCode: true; endWidth: 92; Meter { value: sign.modelData.cpu; width: 88; filled: sign.shown } }
                            Entry { text: "Disk"; end: Math.round(sign.modelData.disk * 100) + " %"; endCode: true; endWidth: 92; Meter { value: sign.modelData.disk; width: 88; filled: sign.shown } }
                        }
                    }
                }

                Item {
                    id: foot
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 22
                    Type { anchors.verticalCenter: parent.verticalCenter; style: "caption"; text: "An example: no host is asked yet"; color: Ap.textMuted }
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
            cellX: 1; cellY: 5; cellW: 6; cellH: 1; turn: 6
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
                Timer { id: thought; interval: 2400; onTriggered: { ask.thinking = false; ask.text = ""; root.asking = false } }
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
            windowW: 12; windowH: 7
            title: "Deploy to git-01"; status: "Waits for you"; tone: "go"
            note: "Three commits of server-base go to the instance below"

            // Either answer closes the window; the glass it shrinks back to then goes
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

    /// The networks of the example in their order, each with a pictogram of its name, and their numbers
    readonly property var networks: ["management", "clients", "development", "media", "aperture", "core", "monitoring", "dmz"]
    readonly property var networkIds: ({ management: "01", clients: "10", development: "20", media: "30", aperture: "40", core: "50", monitoring: "60", dmz: "90" })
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
