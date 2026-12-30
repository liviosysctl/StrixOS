// Messages top right, level with the windows (Notification in StrixUI). A popup shows each new message
// for its time; Super N and the bell of the bar open all of them, with the ones sent away earlier in this
// session under them. Critical ones stay until dismissed, also when quiet.
// A click on a message opens what it is about, where the app gave it that, and sends it away; the x
// only sends it away. In the panel the keys do it as well: Delete sends the marked
// one away and Enter opens it or presses its button. A click on an earlier one shows all it said. "Clear all"
// can be taken back for a moment. A new one slides in from the edge of the screen, cut in like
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
    /// The bar of the screen it is open on: a click there is none beside it (Bar)
    property var beside: []

    WlrLayershell.namespace: "strix-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    // Only a surface that may have the keys gives them back to the window from before. Otherwise
    // Hyprland hands them to whatever lies under the pointer
    WlrLayershell.keyboardFocus: Notifs.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    // As tall as the screen: cut to the messages it would change its size with each of them, and the
    // ones that stay were outside it, and gone from the screen, until they had moved up
    anchors { top: true; right: true; bottom: true }
    // As far down as the bar reaches, also beside it: where the windows begin
    margins.top: Theme.barHeight
    // Up to the edge of the screen, so a message that slides in or out is not cut off before it, and
    // with room for the shadows at the left. Only the messages take the pointer: beside them it
    // reaches the window behind
    implicitWidth: column.x + column.width + 2 * Theme.space2
    color: "transparent"
    visible: shown.length > 0 || Notifs.open
    mask: Region { item: column }

    /// Who sent it, unless the title says so already, and when; the day too where it is not this one
    function stamp(app, title, at) {
        const who = app === title ? "" : app
        if (!at) return who
        const when = new Date(at)
        return (who ? who + "\u2003" : "") + Qt.formatDateTime(when, when.toDateString() === new Date().toDateString() ? "HH:mm" : "ddd HH:mm")
    }

    Connections {
        target: Notifs
        // What was seen in the panel does not pop up once more when it closes
        function onOpenChanged() { if (Notifs.open) win.fresh = win.fresh.filter(n => n.urgency === NotificationUrgency.Critical) }
        function onListChanged() {
            const known = new Set(win.fresh)
            const last = Notifs.list[Notifs.list.length - 1]
            win.fresh = win.fresh.filter(n => Notifs.list.indexOf(n) >= 0)
            if (last && !known.has(last) && (!Notifs.hushed || last.urgency === NotificationUrgency.Critical))
                // Of the tools for the screen only the last one: a few pictures in a row fill no screen
                win.fresh = win.fresh.filter(n => n.appName !== "Capture" || last.appName !== "Capture").concat([last])
        }
    }

    // Where the pointer is: a press on a message runs across the others
    Stage {
        anchors.fill: parent

        Column {
            id: column
            x: Theme.space7
            y: Theme.space2
            width: 320
            spacing: Theme.space2
            // The keys reach the panel while it is open (the focus grab of its WayOut)
            focus: true
            Keys.onPressed: event => Popups.key(event)
            WayOut {
                name: "notifications"
                open: Notifs.open
                windows: [win].concat(win.beside)
                first: column
                arrows: true
                onAsked: Popups.show("notifications", Popups.here())
                onDismissed: Popups.leave(["notifications"], Popups.screen)
            }

            move: Transition {
                NumberAnimation { property: "y"; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }

            Repeater {
                id: messages
                // Only what is new is made: a message that is already shown keeps its place
                model: ScriptModel { values: win.shown }
                Notification {
                    id: note
                    required property var modelData
                    required property int index
                    width: column.width
                    // Its shadow falls beside it, which the message itself would cut off
                    clip: false

                    /// Strix itself sent it: then its owl stands where the symbol is, and turns into the sign
                    /// of what it is about
                    readonly property bool own: Notifs.own(modelData)

                    // It arrives from the edge of the screen, cut in from there, and goes by folding
                    // into a line of light (Notification in StrixUI)
                    symbol: own ? 44 : Theme.icon
                    iconName: own ? "" : modelData.urgency === NotificationUrgency.Critical ? "triangle-alert" : "bell"
                    title: modelData.summary
                    body: modelData.body
                    // When it came, where it can stand for longer than a moment
                    readonly property var past: Notifs.history.find(h => h.id === modelData.id) || null
                    readonly property bool lasts: Notifs.open || modelData.urgency === NotificationUrgency.Critical
                    time: win.stamp(modelData.appName, modelData.summary, lasts && past ? past.at : 0)
                    urgency: modelData.urgency === NotificationUrgency.Critical ? "critical" : "normal"
                    // What a click on the message does in the app that sent it is no button beside others
                    readonly property var usual: modelData.actions.find(a => a.identifier === "default") || null
                    readonly property var buttons: modelData.actions.filter(a => a !== usual)
                    actions: buttons.map(a => a.text)
                    onAction: index => buttons[index].invoke()
                    HoverHandler { id: at }
                    // A message of the tools for the screen shows what was taken, under its words
                    height: implicitHeight + (shot.wanted ? shot.height + Theme.space3 : 0)
                    CaptureNote {
                        id: shot
                        note: note.modelData
                        x: Theme.space3
                        y: note.implicitHeight
                        width: note.width - 2 * Theme.space3
                        // Among all the others it takes less room
                        most: Notifs.open ? 96 : 180
                        onDone: if (!Notifs.open) note.leave(() => win.fresh = win.fresh.filter(n => n !== note.modelData))
                    }
                    readonly property bool atShot: shot.wanted && at.hovered && at.point.position.y >= shot.y
                    readonly property bool atCross: at.hovered && at.point.position.x > width - Theme.control && at.point.position.y < Theme.control

                    // In the panel a message is one stop for Tab and the arrows
                    readonly property bool visualFocus: activeFocus
                    activeFocusOnTab: Notifs.open
                    FocusRing { target: note; targetRadius: note.radius; anchors.margins: 0 }
                    Keys.onPressed: event => {
                        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                        if (enter && modelData.actions.length > 0) (note.usual || note.buttons[0]).invoke()
                        else if (enter || event.key === Qt.Key_Delete) {
                            // On to the next one before this one folds away
                            const next = messages.itemAt(index + 1) || messages.itemAt(index - 1)
                            if (next) next.forceActiveFocus()
                            note.dismissed()
                        }
                        else return
                        event.accepted = true
                    }
                    // In the place of the symbol, as high as two lines and larger than any symbol
                    Loader {
                        active: note.own
                        x: Theme.space3
                        y: Theme.space3
                        sourceComponent: StrixMark {
                            width: note.symbol
                            height: note.symbol
                            ink: Theme.text
                            Accessible.ignored: true
                            sign: Notifs.sign(note.modelData)
                            // In the panel it is there already
                            arrive: !Notifs.open
                            bad: note.urgency === "critical"
                        }
                    }
                    // the panel keeps them; a popup leaves after its time, a critical one never
                    Timer {
                        running: !Notifs.open && !at.hovered && (modelData.urgency !== NotificationUrgency.Critical || Play.active)
                        interval: modelData.expireTimeout > 0 ? modelData.expireTimeout * 1000 : 6000
                        onTriggered: note.leave(() => win.fresh = win.fresh.filter(n => n !== modelData))
                    }
                    onDismissed: {
                        if (atShot && !activeFocus) return
                        if (usual && !atCross && !activeFocus) {
                            // It goes with that, and this with it, unless it asks to stay
                            const stays = modelData.resident
                            usual.invoke()
                            if (!stays) return
                        }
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

                    // Nothing to bring: he has the time for something of his own
                    Item {
                        visible: Butler.on && Notifs.earlier.length === 0 && Notifs.count === 0 && !undo.shown
                        width: parent.width
                        height: 268
                        ButlerFace { width: parent.width; height: 200; moves: Notifs.open && parent.visible }
                        Column {
                            y: 204
                            width: parent.width
                            Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; textStyle: "subtitle"; text: "No messages" }
                            Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Theme.textMuted; text: "What apps have to say stands here." }
                        }
                    }
                    Contours {
                        visible: !Butler.on && Notifs.earlier.length === 0 && Notifs.count === 0 && !undo.shown
                        width: parent.width
                        height: 200
                        sign: "notifications"
                        title: "No messages"
                        text: "What apps have to say stands here."
                    }
                    Item {
                        visible: Notifs.earlier.length > 0 || Notifs.count > 0
                        width: parent.width
                        height: Theme.control
                        Label {
                            x: Theme.space2
                            anchors.verticalCenter: parent.verticalCenter
                            textStyle: "label"
                            color: Theme.text
                            text: Notifs.earlier.length > 0 ? "Earlier" : "Nothing earlier"
                        }
                        Button {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            variant: "quiet"
                            text: "Clear all"
                            onClicked: {
                                Sounds.play("remove")
                                undo.offer("All notifications cleared", Notifs.clear())
                            }
                        }
                    }
                    Repeater {
                        model: Notifs.earlier.slice(0, 8)
                        Column {
                            id: past
                            required property var modelData
                            property bool open: false
                            width: earlier.width
                            ListRow {
                                id: line
                                width: parent.width
                                text: past.modelData.summary
                                detail: win.stamp(past.modelData.app, past.modelData.summary, past.modelData.at)
                                onClicked: past.open = !past.open
                            }
                            Item {
                                visible: past.open
                                width: parent.width
                                height: words.implicitHeight + Theme.space2
                                HoverHandler { id: over }
                                Label {
                                    id: words
                                    anchors { left: parent.left; right: copy.left; leftMargin: Theme.space2; rightMargin: Theme.space1 }
                                    wrapMode: Text.Wrap
                                    textStyle: "caption"
                                    color: Theme.textMuted
                                    text: past.modelData.body || past.modelData.summary
                                }
                                CopyButton {
                                    id: copy
                                    anchors { right: parent.right; top: parent.top }
                                    copies: past.modelData.body || past.modelData.summary
                                    near: over.hovered
                                }
                            }
                        }
                    }
                    UndoLine { id: undo; width: parent.width; active: Notifs.open }
                }
            }
        }
    }
}
