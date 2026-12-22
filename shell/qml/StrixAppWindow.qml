// What stands in the window of the Strix app (StrixApp): the parts at the left, the one that is open
// beside them, and at the right the thing that is open (StrixAppItem). Without the assistant or
// without a sign-in it says so instead, with what can be done.
// Keys: Ctrl K searches, Ctrl 1 to 8 goes to a part, Alt Left goes back, Escape closes what is open
// beside the part.
import QtQuick
import Strix

Stage {
    id: root

    required property var app
    readonly property var store: app.store
    readonly property bool ready: store.signedIn
    /// The list at the left shows only its symbols
    readonly property bool narrow: width < 1000
    /// The thing covers the part where both have no room beside each other
    readonly property bool over: body.width - Theme.space3 < 860

    StrixAppSide { id: side; app: root.app; narrow: root.narrow; x: Theme.space3; y: Theme.space3; height: root.height - 2 * Theme.space3; onSearched: search.show("") }

    Item {
        id: body
        anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: Theme.space3; rightMargin: Theme.space3; topMargin: Theme.space3; bottomMargin: Theme.space3 }

        // The part that is open. It stays while one goes back and forth, so it is made once
        Item {
            id: stage
            visible: root.ready
            height: parent.height
            width: parent.width - (beside.visible && !root.over ? beside.width + Theme.space3 : 0)
            Repeater {
                model: root.app.parts
                Loader {
                    id: slot
                    required property var modelData
                    readonly property bool shown: root.app.part === modelData.id
                    property bool made: false
                    onShownChanged: if (shown) { made = true; enter.restart() }
                    Component.onCompleted: if (shown) made = true
                    anchors.fill: parent
                    active: made && root.ready
                    visible: shown
                    source: Qt.resolvedUrl("StrixApp" + ({ today: "Today", glados: "Chat", todos: "Todos", calendar: "Calendar", tickets: "Tickets", notes: "Notes", docs: "Docs", homelab: "Homelab" })[modelData.id] + ".qml")
                    onLoaded: item.app = root.app
                    Binding { target: slot.item; property: "shown"; value: slot.shown && root.app.open; when: slot.status === Loader.Ready }
                    transform: Translate { id: shift }
                    ParallelAnimation {
                        id: enter
                        NumberAnimation { target: shift; property: "y"; from: Theme.space3; to: 0; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                        NumberAnimation { target: slot; property: "opacity"; from: 0; to: 1; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                    }
                }
            }
        }

        // Over the part it stands on the ground of the window, or the part would show through
        Rectangle { visible: beside.visible && root.over; anchors.fill: beside; radius: beside.radius; color: Theme.background }
        StrixAppItem {
            id: beside
            app: root.app
            visible: root.ready && root.app.item !== ""
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: root.over ? Math.min(parent.width, 520) : Math.max(360, Math.min(460, parent.width * 0.34))
        }

        // ------------------------------------------------------------------ Not there yet
        EmptyState {
            visible: !root.ready && (root.store.status !== null || !root.store.there)
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.space5, 480)
            title: !root.store.there ? "The assistant of this computer is not running."
                : root.store.login ? "Confirm " + root.store.login.code + " in the browser." : "Not signed in to the homelab."
            text: !root.store.there ? "It holds the sign-in and speaks with the homelab. Started, this window fills by itself."
                : root.store.login ? "The page of the sign-in is open; this window follows once you confirmed." : "Sign in once; this computer keeps the sign-in."
            action: !root.store.there ? "Start it" : root.store.login ? "" : "Sign in"
            onTriggered: if (!root.store.there) root.store.wake(); else root.store.signIn()
        }
    }

    StrixAppSearch { id: search; anchors.fill: parent; app: root.app }
    Connections { target: root.app; function onSearchWanted() { search.show("") } }

    Shortcut { sequences: ["Ctrl+K", "Ctrl+F"]; enabled: root.ready; onActivated: search.show("") }
    Shortcut { sequences: ["Alt+Left", StandardKey.Back]; onActivated: root.app.back() }
    Shortcut { sequence: "Escape"; enabled: !search.shown && root.app.item !== ""; onActivated: root.app.item = "" }
    Repeater {
        model: root.app.parts
        Item {
            required property var modelData
            required property int index
            Shortcut { sequence: "Ctrl+" + (index + 1); onActivated: root.app.go(modelData.id) }
        }
    }
    // The button of the mouse that goes back
    MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.BackButton; onClicked: root.app.back() }
}
