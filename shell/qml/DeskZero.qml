// Desktop 0, the desktop of the assistant, as the wallpaper shows it (Background): the wall of
// the design system Aperture (flake input strix-aperture, import Aperture) with the greeting of
// GLaDOS and a few plates on its grid. The bar of this desktop is the rail (Rail), in the first
// column of cells.
//
// The plates are examples, nothing stands behind them yet: this is the place, the assistant
// moves in later and then builds its own. What works already is what a plate can do: a task is
// ticked, the plate with more to show opens to the size of a window, the question on smoked
// glass opens its details and goes when it is answered.
//
// When the desktop comes to the front, everything on it arrives in turn (Desk.arrive): the
// lights flicker on, the lens opens, the greeting writes itself, the plates rise one after the
// other, the smoked glass slips in last.
import QtQuick
import Quickshell
import Strix
import Aperture

Item {
    id: root

    /// This screen shows Desktop 0
    property bool active: false

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property int hour: clock.date.getHours()

    // The design system of this desktop moves as little as the rest of the shell does
    Binding { target: Ap; property: "reducedMotion"; value: Theme.reducedMotion }

    onActiveChanged: if (active) desk.arrive()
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
            cellX: 7; cellY: 2; cellW: 3; cellH: 3; turn: 5
            index: "03"; title: "Facility"; status: "Online"; tone: "success"
            Repeater {
                model: root.hosts
                Entry { id: host; required property var modelData; code: modelData[0]; Meter { value: host.modelData[1] } }
            }
            Rule {}
            Entry { running: true; tone: "go"; text: "Building"; Lamps { count: 4; step: 2 } }

            more: Item {
                anchors.fill: parent
                Flow {
                    width: parent.width
                    spacing: Ap.space6
                    Repeater {
                        model: [["Processor", 1, "%"], ["Memory", 2, " GiB"], ["Disk", 3, "%"]]
                        Column {
                            id: share
                            required property var modelData
                            width: 4 * Ap.cell
                            Type { style: "label"; text: share.modelData[0] }
                            Repeater {
                                model: root.hosts
                                Entry {
                                    id: measure
                                    required property var modelData
                                    code: modelData[0]
                                    end: (share.modelData[1] === 2 ? modelData[2] * 32 : modelData[share.modelData[1]] * 100).toFixed(share.modelData[1] === 2 ? 1 : 0) + share.modelData[2]
                                    endCode: true
                                    Meter { value: measure.modelData[share.modelData[1]]; width: 2 * Ap.cell }
                                }
                            }
                        }
                    }
                    Column {
                        width: 4 * Ap.cell
                        Type { style: "label"; text: "Build of server-base" }
                        Entry { running: true; tone: "go"; text: "Step 2 of 4"; Lamps { count: 4; step: 2 } }
                        Entry { text: "Fetch"; end: "00:41"; endCode: true }
                        Entry { text: "Compile"; end: "since 14:21"; now: true }
                        Entry { text: "Test" }
                        Entry { text: "Publish" }
                    }
                }
                Type { anchors.bottom: parent.bottom; style: "caption"; text: "An example: no host is asked yet"; color: Ap.textMuted }
            }
        }
        Plate {
            cellX: 1; cellY: 5; cellW: 6; cellH: 1; turn: 6
            Field { width: parent.width; placeholder: "Ask GLaDOS"; symbol: "corner-down-left" }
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
            title: "Deploy to git-01"; status: "Waits for you"; tone: "go"

            // Either answer closes the window; the glass it shrinks back to then goes
            function answer() {
                open = false
                answered.restart()
            }
            Timer { id: answered; interval: Ap.ms(Ap.durMove) + 60; onTriggered: question.leave() }

            more: Item {
                anchors.fill: parent
                Flow {
                    width: parent.width
                    spacing: Ap.space6
                    Column {
                        width: 4 * Ap.cell
                        Type { style: "label"; text: "What" }
                        Pair { label: "Repository"; value: "server-base"; code: true }
                        Pair { label: "Target"; value: "git-01"; code: true }
                        Pair { label: "Branch"; value: "main"; code: true }
                        Pair { label: "Commits"; value: "3" }
                    }
                    Column {
                        width: 4 * Ap.cell
                        Type { style: "label"; text: "Commits" }
                        Entry { code: "a41c9e2"; text: "Pin the base image" }
                        Entry { code: "7d03f1b"; text: "Add the backup timer" }
                        Entry { code: "e98a224"; text: "Raise the log limit" }
                    }
                    Column {
                        width: 4 * Ap.cell
                        Type { style: "label"; text: "After the deploy" }
                        Entry { checkable: true; option: true; checked: true; text: "Restart the service" }
                        Entry { checkable: true; option: true; checked: true; text: "Keep the old release for a day" }
                        Entry { checkable: true; option: true; text: "Tell me when it is done" }
                    }
                }
                Row {
                    anchors { right: parent.right; bottom: parent.bottom; bottomMargin: Ap.space1 }
                    spacing: Ap.space3
                    Pill { text: "Deny"; onClicked: details.answer() }
                    Pill { text: "Approve"; go: true; onClicked: details.answer() }
                }
                Row {
                    anchors { bottom: parent.bottom; bottomMargin: Ap.space1 }
                    height: Ap.control
                    spacing: Ap.space2
                    Core { anchors.verticalCenter: parent.verticalCenter; size: 20; still: true }
                    Type { anchors.verticalCenter: parent.verticalCenter; style: "caption"; text: "GLaDOS asks for approval. An example: nothing is deployed."; color: Ap.textMuted }
                }
            }
        }
    }

    /// The hosts of the example: name, share of the processor, of the memory, of the disk
    readonly property var hosts: [["hv-01", 0.17, 0.23, 0.62], ["git-01", 0.06, 0.05, 0.34], ["ci-01", 0.62, 0.14, 0.71], ["mon-01", 0.11, 0.04, 0.48], ["prx-01", 0.04, 0.01, 0.12]]
}
