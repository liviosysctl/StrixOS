// While one of the staff works on this desktop, a small plate at the lower edge of every screen
// says who does what, and stops it (StaffCursors). It stands above the place of the volume and the
// dock and over windows that fill the screen: it is there for as long as somebody acts.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Strix

Scope {
    id: root

    /// The members (cursors.json), and those of them whose task runs
    required property var all
    required property var working
    signal stopped()

    /// What it said last stays written while it goes
    property var tasks: []
    onWorkingChanged: if (working.length > 0) tasks = working.map(who => ({ who: who, goal: root.all[who].acting }))

    Presence { id: presence; open: root.working.length > 0 }

    Variants {
        model: presence.present ? Quickshell.screens : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "strix-staff-bar"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            anchors.bottom: true
            // Over the plate of the volume (VolumeOsd), with the room this one rises through below
            margins.bottom: Theme.space7 + Theme.control + 3 * Theme.space2
            implicitWidth: plate.width
            implicitHeight: plate.height + Theme.space2
            color: "transparent"
            // Only the plate takes the pointer
            mask: Region { item: plate }

            Surface {
                id: plate
                elevation: "pop"
                inset: Theme.space1
                y: Theme.space2 * (1 - presence.shown)
                opacity: presence.shown
                width: Theme.space2 + tasks.width + Theme.space4 + stop.width + Theme.space1
                height: tasks.height + 2 * Theme.space1

                Column {
                    id: tasks
                    x: Theme.space2
                    y: Theme.space1
                    Repeater {
                        model: root.tasks
                        Row {
                            id: task
                            required property var modelData
                            height: Theme.control
                            spacing: Theme.space2
                            StaffMark { anchors.verticalCenter: parent.verticalCenter; who: task.modelData.who; size: 20 }
                            Label { id: name; anchors.verticalCenter: parent.verticalCenter; textStyle: "label"; text: Staff.name(task.modelData.who) }
                            Label {
                                anchors.baseline: name.baseline
                                width: Math.min(implicitWidth, 420, win.modelData.width * 0.5)
                                elide: Text.ElideRight
                                color: Theme.textMuted
                                text: task.modelData.goal
                            }
                        }
                    }
                }
                Button {
                    id: stop
                    anchors { right: parent.right; rightMargin: Theme.space1; verticalCenter: parent.verticalCenter }
                    text: "Stop"
                    onClicked: root.stopped()
                }
            }
        }
    }
}
