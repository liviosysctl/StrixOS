// The window of Settings: the list of the pages with its search at the left, the page beside it, and
// what counts for both: the keys, the question before something that cannot be taken back.
// Escape goes one step back at a time: what is open over the page and the field being typed into
// (they take it themselves), the search, the page, at last the window. Typing starts the search.
import QtQuick
import QtQuick.Window
import Strix

Stage {
    id: root

    /// The scope of Settings (Settings.qml)
    required property var settings
    /// Too narrow for the list with its names: it shows its symbols only
    readonly property bool narrow: width < 760

    /// Nothing has the focus any more: what had it is gone from the page
    function release() { rest.forceActiveFocus() }

    /// Asks before something that cannot be taken back: { title, text, accept }
    function confirm(question, done) {
        dialogs.question = question
        dialogs.done = done
        dialogs.from = rest.Window.activeFocusItem
        dialogs.active = true
        dialogs.item.open()
    }

    /// Says what was done, at the lower edge for a moment, with the way back where there is one
    function say(text, undo) { said.active = true; said.item.show(text, undo) }

    /// Whether that row of the page stands in sight
    function shows(row) { return pane.shows(row) }

    Component.onCompleted: { root.settings.window = root; rest.forceActiveFocus() }
    Component.onDestruction: if (root.settings) root.settings.window = null

    Connections {
        target: root.settings
        function onAskedChanged() { side.leave(); rest.forceActiveFocus() }
        function onOpenChanged() { if (root.settings.open) { side.leave(); rest.forceActiveFocus() } }
    }

    // The window begins in the sky, and its edge catches the light; its corners are those of hyprland.lua
    SkyHead { width: parent.width; height: 230 }
    Lit { lies: 0; dust: 0; radius: 17 }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: true

        // Holds the focus while nothing in the window has it: the keys then walk along the list
        Item { id: rest; focus: true }

        /// The control before or after the one with the focus, inside `within`
        function step(within, forward) {
            const from = Window.activeFocusItem
            if (!from || !keys.inside(from, within)) { keys.first(); return }
            const item = from.nextItemInFocusChain(forward)
            // The first and the last control of the page are the ends
            if (item && keys.inside(item, within)) item.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason)
        }
        function first() {
            const item = pane.column.nextItemInFocusChain(true)
            if (item && keys.inside(item, pane)) item.forceActiveFocus(Qt.TabFocusReason)
        }
        function inside(item, within) {
            for (let p = item; p; p = p.parent) if (p === within) return true
            return false
        }

        Keys.onPressed: event => {
            const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            const at = Window.activeFocusItem
            const inPage = !!at && keys.inside(at, pane)
            event.accepted = true
            if (event.key === Qt.Key_Escape) {
                if (side.searching) side.leave()
                // Out of a field that did not take it itself
                else if (inPage && at.cursorPosition !== undefined) rest.forceActiveFocus()
                else if (!root.settings.back()) root.settings.open = false
            } else if (event.key === Qt.Key_F && event.modifiers === Qt.ControlModifier) {
                side.search("")
            } else if (event.key === Qt.Key_W && event.modifiers === Qt.ControlModifier) {
                root.settings.open = false
            } else if (event.key === Qt.Key_Back || event.key === Qt.Key_Left && event.modifiers === Qt.AltModifier) {
                root.settings.back()
            } else if (event.key === Qt.Key_Down && plain) {
                if (inPage) keys.step(pane.column, true)
                else side.step(1)
            } else if (event.key === Qt.Key_Up && plain) {
                if (inPage) keys.step(pane.column, false)
                else side.step(-1)
            } else if (event.key === Qt.Key_Right && plain && !inPage) {
                keys.first()
            } else if (event.key === Qt.Key_Left && plain && inPage) {
                rest.forceActiveFocus()
            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && inPage && typeof at.click === "function") {
                // Buttons take only Space by themselves
                at.click()
            } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                pane.turn(event.key === Qt.Key_PageDown ? 1 : -1)
            } else if (plain && event.text.length === 1 && event.text >= "!") {
                side.search(event.text)
            } else {
                event.accepted = false
            }
        }

        SettingsPane {
            id: pane
            x: side.rest
            width: parent.width - x
            height: parent.height
            settings: root.settings
        }

        // Over the page: narrow, it opens its names over it while it is searched
        SettingsSide {
            id: side
            height: parent.height
            settings: root.settings
            narrow: root.narrow
            onReleased: rest.forceActiveFocus()
        }
    }

    // The ring of a button is drawn inside its background, which cuts it off (StrixUI): it stands
    // around the button here
    FocusRing {
        readonly property Item at: Window.activeFocusItem
        parent: at && at.background && at.background.clip ? at : root
        target: parent === root ? null : parent
    }

    // The buttons of a mouse that go back, as in a browser
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton
        onClicked: root.settings.back()
    }

    Loader { id: said; active: false; sourceComponent: Toast { } }

    Loader {
        id: dialogs
        property var question: ({})
        property var done: null
        /// What had the focus when it asked: it gets it back, if it is still there
        property Item from: null
        function leave() {
            const to = dialogs.from && dialogs.from !== rest && dialogs.from.visible && dialogs.from.enabled ? dialogs.from : rest
            dialogs.from = null
            // The popup gave the focus back itself, without the ring: only a new focus shows it
            rest.forceActiveFocus()
            to.forceActiveFocus(Qt.TabFocusReason)
        }
        active: false
        sourceComponent: SettingsQuestion {
            title: dialogs.question.title || ""
            text: dialogs.question.text || ""
            acceptText: dialogs.question.accept || ""
            danger: true
            onAccepted: if (dialogs.done) dialogs.done()
            onClosed: Qt.callLater(dialogs.leave)
        }
    }
}
