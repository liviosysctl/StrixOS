// What stands in the window of the Strix app (StrixApp): the parts at the left, and beside them the
// one that is open.
// A part may take what is typed (type) and a step back (back) for itself.
// Keys: Ctrl 1 and 2 go to a part, Alt Left goes back. Up and Down walk along the parts, Right goes
// into the one that is open, Left back; Return presses, Page Up and Page Down turn the page. Escape
// goes one step back at a time: the field one types into, what is open in the part, at last the
// window.
import QtQuick
import QtQuick.Window
import Strix

Stage {
    id: root

    required property var app
    /// The list at the left shows only its symbols
    readonly property bool narrow: width < 1000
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
            const inPage = !!at && keys.inside(at, body)
            const types = inPage && at.cursorPosition !== undefined && !at.readOnly
            const part = root.current()
            event.accepted = true
            if (event.key === Qt.Key_Escape) {
                // Half a line left behind would stand before the next one. Ctrl Z brings it back.
                if (types) { keys.empty(at); rest.forceActiveFocus() }
                else if (!part || !part.back || !part.back()) root.app.open = false
            } else if (event.key === Qt.Key_W && event.modifiers === Qt.ControlModifier) root.app.open = false
            else if (event.key === Qt.Key_Down && plain) { if (inPage) keys.step(true); else keys.walk(1) }
            else if (event.key === Qt.Key_Up && plain) { if (inPage) keys.step(false); else keys.walk(-1) }
            else if (event.key === Qt.Key_Right && plain && !inPage) keys.first(body)
            else if (event.key === Qt.Key_Left && plain && inPage) rest.forceActiveFocus()
            else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && plain && at && typeof at.click === "function") at.click()
            else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && plain && !inPage) keys.first(body)
            else if (event.key === Qt.Key_PageDown) keys.turn(0.9)
            else if (event.key === Qt.Key_PageUp) keys.turn(-0.9)
            else if (event.key === Qt.Key_Home && !types) keys.turn(0, "start")
            else if (event.key === Qt.Key_End && !types) keys.turn(0, "end")
            else if (plain && !types && part && part.type && event.text.length === 1 && event.text > " ") part.type(event.text)
            else event.accepted = false
        }

        StrixAppSide { id: side; app: root.app; narrow: root.narrow; height: root.height }

        Item {
            id: body
            anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: root.air; rightMargin: root.air; topMargin: Theme.space5; bottomMargin: Theme.space3 }

            // The part that is open. It stays while one goes back and forth, so it is made once
            Item {
                id: stage
                anchors.fill: parent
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
                        // part is opened
                        width: Math.min(stage.width, modelData.wide)
                        height: stage.height
                        active: made
                        visible: shown
                        source: Qt.resolvedUrl("StrixApp" + ({ store: "Store", update: "Update" })[modelData.id] + ".qml")
                        onLoaded: item.app = root.app
                        Binding { target: slot.item; property: "air"; value: root.air; when: slot.status === Loader.Ready }
                        Binding { target: slot.item; property: "room"; value: stage.width; when: slot.status === Loader.Ready }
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
        }
    }

    // The ring of a button is drawn inside its background, which cuts it off (StrixUI): it stands
    // around the button here, as in Settings
    FocusRing {
        parent: root.at && root.at.background && root.at.background.clip ? root.at : root
        target: parent === root ? null : parent
    }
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
