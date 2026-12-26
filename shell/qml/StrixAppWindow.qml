// What stands in the window of the Strix app (StrixApp): the parts at the left, the one that is open
// beside them, and at the right the thing that is open (StrixAppItem). Without its service or
// without a sign-in it says so instead, with what can be done; the parts of this computer (`here`)
// need neither.
// A part may take what is typed (type) and a step back (back) for itself.
// Keys: Ctrl K or typing searches, Ctrl 1 to 9 goes to a part, Alt Left goes back. Up and Down walk
// along the parts, Right goes into the one that is open and on to the thing beside it, Left back;
// Return presses, Page Up and Page Down turn the page. Escape goes one step back at a time: the
// search, the field one types into, the thing beside the part, at last the window.
import QtQuick
import QtQuick.Window
import Strix

Stage {
    id: root

    required property var app
    readonly property var store: app.store
    readonly property bool ready: store.signedIn || !!(app.parts.find(p => p.id === app.part) || {}).here
    /// The list at the left shows only its symbols
    readonly property bool narrow: width < 1000
    /// The thing covers the part where both have no room beside each other
    readonly property bool over: body.width - Theme.space5 < 860
    /// The room between the lines and what stands beside them
    readonly property int air: narrow ? Theme.space5 : 44

    readonly property Item at: Window.activeFocusItem
    onAtChanged: if (at && at.visualFocus) keys.reveal(at)
    /// The part that is open, as it is on the screen
    function current() {
        const slot = slots.itemAt(root.app.parts.findIndex(p => p.id === root.app.part))
        return slot ? slot.item : null
    }
    /// The keys belong to the list of the parts again
    function land() { rest.forceActiveFocus() }
    Component.onCompleted: root.land()
    Connections {
        target: root.app
        function onPartChanged() { root.land() }
        function onOpenChanged() { if (root.app.open) root.land() }
    }

    // The window begins in the sky; around the pointer the dots of the light come up
    SkyHead { width: parent.width; height: 250 }
    Lit { edge: 0; lies: 0; dust: 0; radius: 17 }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: true

        // Holds the focus while nothing in the window has it
        Item { id: rest; focus: true }

        /// What had the focus in the part before one went on to the thing beside it
        property Item before: null
        function inside(item, within) {
            for (let p = item; p; p = p.parent) if (p === within) return true
            return false
        }
        function first(within) {
            const item = within.nextItemInFocusChain(true)
            if (item && keys.inside(item, within)) item.forceActiveFocus(Qt.TabFocusReason)
        }
        function step(forward) {
            const item = root.at.nextItemInFocusChain(forward)
            // The first and the last are the ends
            if (item && keys.inside(item, body)) item.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason)
        }
        function walk(by) {
            const n = root.app.parts.findIndex(p => p.id === root.app.part) + by
            if (n < 0 || n >= root.app.parts.length) return
            root.app.go(root.app.parts[n].id)
            rest.forceActiveFocus()
        }
        function empty(field) {
            // The cursor moves first, or the field takes typing and deleting for one step (StepBack)
            field.cursorPosition = field.cursorPosition === 0 ? field.text.length : 0
            field.remove(0, field.text.length)
        }
        /// What the keyboard reaches is scrolled to
        function reveal(item) {
            for (let p = item.parent; p; p = p.parent) {
                if (p.contentItem === undefined || p.contentY === undefined) continue
                const y = item.mapToItem(p.contentItem, 0, 0).y, air = Theme.space3
                if (y - air < p.contentY) p.contentY = Math.max(p.originY, y - air)
                else if (y + item.height + air > p.contentY + p.height) p.contentY = Math.max(p.originY, Math.min(p.originY + p.contentHeight - p.height, y + item.height + air - p.height))
                return
            }
        }
        /// Turns the part by a part of its height; `to` "start" or "end" goes all the way
        function turn(by, to) {
            const part = root.current(), page = part ? part.scroller || null : null
            if (!page) return
            const end = Math.max(page.originY, page.originY + page.contentHeight - page.height)
            turning.stop()
            turning.target = page
            turning.to = to === "start" ? page.originY : to === "end" ? end : Math.max(page.originY, Math.min(end, page.contentY + by * page.height))
            turning.start()
        }
        NumberAnimation { id: turning; property: "contentY"; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }

        Keys.onPressed: event => {
            // The button that was pressed last may be gone: the next key finds the view as it is now
            if (root.at && !root.at.visible && keys.inside(root.at, body) && [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right, Qt.Key_Return, Qt.Key_Enter].includes(event.key)) {
                keys.first(body)
                event.accepted = true
                return
            }
            const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)), at = root.at
            const inThing = !!at && keys.inside(at, beside), inPage = !!at && keys.inside(at, body)
            const types = inPage && at.cursorPosition !== undefined && !at.readOnly
            const part = root.current()
            event.accepted = true
            if (event.key === Qt.Key_Escape) {
                // Half a line left behind would stand before the next one. Ctrl Z brings it back.
                if (types) { keys.empty(at); rest.forceActiveFocus() }
                else if (root.app.item !== "") root.app.item = ""
                else if (!part || !part.back || !part.back()) root.app.open = false
            } else if (event.key === Qt.Key_W && event.modifiers === Qt.ControlModifier) root.app.open = false
            else if (event.key === Qt.Key_Down && plain) { if (inPage) keys.step(true); else keys.walk(1) }
            else if (event.key === Qt.Key_Up && plain) { if (inPage) keys.step(false); else keys.walk(-1) }
            else if (event.key === Qt.Key_Right && plain && !inPage) keys.first(body)
            else if (event.key === Qt.Key_Right && plain && !inThing && beside.visible) { keys.before = at; keys.first(beside) }
            else if (event.key === Qt.Key_Left && plain && inThing && keys.before && keys.before.visible) keys.before.forceActiveFocus(Qt.BacktabFocusReason)
            else if (event.key === Qt.Key_Left && plain && inPage) rest.forceActiveFocus()
            else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && plain && at && typeof at.click === "function") at.click()
            else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && plain && !inPage) keys.first(body)
            else if (event.key === Qt.Key_PageDown) keys.turn(0.9)
            else if (event.key === Qt.Key_PageUp) keys.turn(-0.9)
            else if (event.key === Qt.Key_Home && !types) keys.turn(0, "start")
            else if (event.key === Qt.Key_End && !types) keys.turn(0, "end")
            else if (plain && !types && root.ready && event.text.length === 1 && event.text > " ") {
                if (!inThing && part && part.type) part.type(event.text)
                else if (root.store.signedIn) search.show(event.text)
            }
            else event.accepted = false
        }

        StrixAppSide { id: side; app: root.app; narrow: root.narrow; height: root.height; onSearched: search.show("") }

        Item {
            id: body
            anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: root.air; rightMargin: root.air; topMargin: Theme.space5; bottomMargin: Theme.space3 }

            // The part that is open. It stays while one goes back and forth, so it is made once
            Item {
                id: stage
                visible: root.ready
                height: parent.height
                width: parent.width - (beside.visible && !root.over ? beside.width : 0)
                Repeater {
                    id: slots
                    model: root.app.parts
                    Loader {
                        id: slot
                        required property var modelData
                        readonly property bool shown: root.app.part === modelData.id
                        property bool made: false
                        onShownChanged: if (shown) { made = true; enter.restart() }
                        Component.onCompleted: if (shown) made = true
                        // No wider than it needs, and always at the same edge: nothing moves when another
                        // part is opened, or a thing beside it
                        width: Math.min(stage.width, modelData.wide)
                        height: stage.height
                        active: made && (root.store.signedIn || !!modelData.here)
                        visible: shown
                        source: Qt.resolvedUrl("StrixApp" + ({ today: "Today", todos: "Todos", calendar: "Calendar", tickets: "Tickets", notes: "Notes", docs: "Docs", homelab: "Homelab", store: "Store", update: "Update" })[modelData.id] + ".qml")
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
            Rectangle { visible: beside.visible && root.over; anchors.fill: beside; color: Theme.background }
            StrixAppItem {
                id: beside
                app: root.app
                visible: root.ready && root.app.item !== ""
                // From edge to edge, as the side
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: -root.air; topMargin: -Theme.space5; bottomMargin: -Theme.space3 }
                width: root.over ? Math.min(parent.width, 520) : Math.max(400, Math.min(640, parent.width * 0.34))
            }

            // ------------------------------------------------------------------ Not there yet
            EmptyState {
                visible: !root.ready && (root.store.status !== null || !root.store.there)
                anchors.centerIn: parent
                width: Math.min(parent.width - 2 * Theme.space5, 480)
                title: !root.store.there ? "The service of the Strix app is not running."
                    : root.store.login ? "Confirm " + root.store.login.code + " in the browser." : "Not signed in to the homelab."
                text: !root.store.there ? "It holds the sign-in and speaks with the homelab. Started, this window fills by itself."
                    : root.store.login ? "The page of the sign-in is open; this window follows once you confirmed." : "Sign in once; this computer keeps the sign-in."
                action: !root.store.there ? "Start it" : root.store.login ? "" : "Sign in"
                onTriggered: if (!root.store.there) root.store.wake(); else root.store.signIn()
            }
        }

        StrixAppSearch { id: search; anchors.fill: parent; app: root.app; onShownChanged: if (!shown) rest.forceActiveFocus() }
    }

    // What did not reach the homelab, in one line at the foot
    Rectangle {
        id: note
        property string said: ""
        visible: said !== ""
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.space5 }
        width: Math.min(parent.width - 2 * Theme.space5, 520)
        height: line.implicitHeight
        radius: Theme.radiusMd
        color: Theme.background
        border { width: Theme.lineHair; color: Theme.borderStrong }
        Notice { id: line; x: Theme.space3; width: parent.width - 2 * x; kind: "error"; word: "Not saved"; text: note.said; action: "Close"; onTriggered: note.said = "" }
        Timer { id: gone; interval: 9000; onTriggered: note.said = "" }
        Connections { target: root.store; function onUnsaved(message) { note.said = message; gone.restart(); Sounds.play("error") } }
    }

    // The ring of a button is drawn inside its background, which cuts it off (StrixUI): it stands
    // around the button here, as in Settings
    FocusRing {
        parent: root.at && root.at.background && root.at.background.clip ? root.at : root
        target: parent === root ? null : parent
    }
    Connections { target: root.app; function onSearchWanted() { search.show("") } }

    Shortcut { sequences: ["Ctrl+K", "Ctrl+F"]; enabled: root.store.signedIn; onActivated: search.show("") }
    Shortcut { sequences: ["Alt+Left", StandardKey.Back]; onActivated: root.app.back() }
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
