// Messages top right under the bar (Notification in StrixUI). A popup shows each new message for
// its time; Super N opens all of them, with the ones sent away earlier in this session under
// them. Critical ones stay until dismissed, also when quiet.
// A click on a message sends it away. A new one slides in from the edge of the screen, cut in like
// an engraving, and the others make room; the ones already there stay where they are. One that goes
// folds into a line of light.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import Strix

PanelWindow {
    id: win

    // what is shown: everything when the panel is open, else the fresh ones
    property var fresh: []
    readonly property var shown: Notifs.open ? Notifs.list : fresh

    WlrLayershell.namespace: "strix-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; right: true }
    // Up to the edge of the screen, so a message that slides in or out is not cut off before it
    // Under the bar, or at the top of the screen when the bar stands at the left (Look)
    margins.top: Math.round(Look.top) + Theme.space2
    implicitWidth: 320 + Theme.space2
    implicitHeight: Math.max(1, column.implicitHeight)
    color: "transparent"
    visible: shown.length > 0 || Notifs.open
    mask: Region { item: column }

    Connections {
        target: Notifs
        function onListChanged() {
            const known = new Set(win.fresh)
            const last = Notifs.list[Notifs.list.length - 1]
            win.fresh = win.fresh.filter(n => Notifs.list.indexOf(n) >= 0)
            if (last && !known.has(last) && (!Notifs.hushed || last.urgency === NotificationUrgency.Critical))
                win.fresh = win.fresh.concat([last])
        }
    }

    // Where the pointer is: a press on a message runs across the others
    Stage {
        anchors.fill: parent

        Column {
            id: column
            width: 320
            spacing: Theme.space2
            // The keys reach the panel while it is open (the focus grab of the bar)
            focus: true
            Keys.onPressed: event => Popups.key(event)
            // The bar keeps the grab: a click on the bell is no click outside
            WayOut {
                name: "notifications"
                open: Notifs.open
                first: column
                arrows: true
                onAsked: Popups.show("notifications", Popups.here())
                onDismissed: Popups.leave(["notifications"], Popups.screen)
            }

            move: Transition {
                NumberAnimation { property: "y"; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }

            Repeater {
                // Only what is new is made: a message that is already shown keeps its place
                model: ScriptModel { values: win.shown }
                Notification {
                    id: note
                    required property var modelData
                    width: column.width

                    /// Which of the staff sent it, or "": then its face stands where the symbol is
                    readonly property string staff: Staff.sender(modelData)

                    // It arrives from the edge of the screen, cut in from there, and goes by folding
                    // into a line of light (Notification in StrixUI)
                    iconName: staff !== "" ? "" : modelData.urgency === NotificationUrgency.Critical ? "triangle-alert" : "bell"
                    title: modelData.summary
                    body: modelData.body
                    time: modelData.appName
                    urgency: modelData.urgency === NotificationUrgency.Critical ? "critical" : "normal"
                    actions: modelData.actions.map(a => a.text)
                    onAction: index => modelData.actions[index].invoke()
                    // The face of who sent it, in the place of the symbol and a little larger,
                    // reaching into the margin; what is critical shows it alarmed
                    StaffMark {
                        visible: note.staff !== ""
                        who: note.staff || "glados"
                        mood: note.modelData.urgency === NotificationUrgency.Critical ? "alert" : Staff.mood(who)
                        size: 24
                        x: Theme.space2
                        y: Theme.space3 - 2
                    }
                    // the panel keeps them; a popup leaves after its time, a critical one never
                    Timer {
                        running: !Notifs.open && (modelData.urgency !== NotificationUrgency.Critical || Play.active)
                        interval: modelData.expireTimeout > 0 ? modelData.expireTimeout * 1000 : 6000
                        onTriggered: note.leave(() => win.fresh = win.fresh.filter(n => n !== modelData))
                    }
                    onDismissed: {
                        if (Notifs.open || modelData.urgency === NotificationUrgency.Critical) note.leave(() => modelData.dismiss())
                        else note.leave(() => win.fresh = win.fresh.filter(n => n !== modelData))
                    }
                }
            }

            // The panel also lists what came earlier and is gone from the screen since
            Surface {
                visible: Notifs.open
                width: column.width
                height: earlier.implicitHeight + 2 * Theme.space2
                elevation: "panel"
                inset: Theme.space2

                Column {
                    id: earlier
                    x: Theme.space2
                    y: Theme.space2
                    width: parent.width - 2 * Theme.space2

                    Item {
                        width: parent.width
                        height: Theme.control
                        Label {
                            x: Theme.space2
                            anchors.verticalCenter: parent.verticalCenter
                            textStyle: "label"
                            color: Theme.text
                            text: Notifs.earlier.length > 0 ? "Earlier" : Notifs.count > 0 ? "Nothing earlier" : cake ? "No messages. The cake is a lie." : "No messages"
                            readonly property bool cake: Egg.chance("notifications", 12)
                        }
                        Button {
                            visible: Notifs.earlier.length > 0 || Notifs.count > 0
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            variant: "quiet"
                            text: "Clear all"
                            onClicked: {
                                for (const n of Notifs.list.slice()) n.dismiss()
                                Notifs.history = []
                            }
                        }
                    }
                    Repeater {
                        model: Notifs.earlier.slice(0, 8)
                        ListRow {
                            required property var modelData
                            width: earlier.width
                            text: modelData.summary
                            detail: modelData.app + " · " + Qt.formatTime(new Date(modelData.at), "HH:mm")
                        }
                    }
                }
            }
        }
    }
}
