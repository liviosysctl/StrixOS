// The store in the Strix app: a field to search the packages of nixpkgs, what fits as a list, and
// the page of one app. Without a search it lists what was installed from here. What is installed is
// updated with Strix itself, so there is nothing to update here.
import QtQuick
import QtQuick.Templates as T
import Quickshell
import Strix
import "StrixAppUpdateWords.js" as Words

Item {
    id: root

    property var app
    property bool shown: false
    /// The whole width the window has for it, and what is free at both sides of that
    property real room: width
    property real air: 0
    /// What Page Up and Page Down turn
    readonly property Item scroller: page.item || list
    /// The app whose page is open, by its name in nixpkgs
    readonly property string attr: app && app.part === "store" ? app.view : ""
    readonly property var shelf: StrixAppStoreShelf
    readonly property string words: field.text.trim()
    /// The answer to what stands in the field is there
    readonly property bool answered: shelf.ready && shelf.answered === words
    /// This computer has no list of nixpkgs
    readonly property bool none: shelf.ready && shelf.list === null
    /// What it is waited for, "" when nothing is
    readonly property string reading: shelf.problem !== "" ? "" : !shelf.ready ? "Reading the list of the apps" : shelf.fetching ? "Fetching the list of the apps" : ""

    Binding { target: StrixAppStoreShelf; property: "open"; value: root.shown }
    onWordsChanged: { list.positionViewAtBeginning(); wait.restart() }
    // What was searched last stays, chosen, so that the next letter takes its place
    onShownChanged: if (shown) { field.field.selectAll(); shelf.search(words) }
    Component.onCompleted: if (shown) shelf.search(words)
    // A pause in typing, not every letter
    Timer { id: wait; interval: 90; onTriggered: root.shelf.search(root.words) }

    /// A letter typed anywhere on the page begins a new search (StrixAppWindow)
    function type(text) {
        if (root.attr !== "") root.app.go("store")
        field.field.forceActiveFocus()
        field.field.text = text
        return true
    }
    // The keys go along to the page of an app and come back to the row it was opened from
    property Item before: null
    property int reason: Qt.OtherFocusReason
    function show(attr, keys) {
        root.before = keys ? root.Window.activeFocusItem : null
        root.reason = keys ? Qt.TabFocusReason : Qt.OtherFocusReason
        root.app.go("store", attr)
    }
    onAttrChanged: {
        if (root.attr !== "") Qt.callLater(() => {
            if (page.item) page.item.land(root.reason)
            root.reason = Qt.OtherFocusReason
        })
        else {
            if (root.app.part === "store") (root.before || list).forceActiveFocus(root.before ? Qt.BacktabFocusReason : Qt.OtherFocusReason)
            if (root.before === field.field) field.field.selectAll()
            root.before = null
        }
    }
    /// Escape: from the page of an app to the list
    function back() {
        if (root.attr === "") return false
        root.app.go("store")
        return true
    }

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        reading: "Store"
        caption: root.shelf.list ? root.shelf.list.packages.toLocaleString(Qt.locale("en_US"), "f", 0) + " packages of nixpkgs" : ""
    }

    Item {
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space5 }

        Item {
            anchors.fill: parent
            visible: root.attr === ""

            SearchField {
                id: field
                width: Math.min(parent.width, 620)
                soft: true
                placeholderText: "Name of an app, or what it does"
                onAccepted: if (root.shelf.hits.length > 0 && root.answered) root.show(root.shelf.hits[0].attr, true)
            }
            Label {
                id: what
                anchors { left: parent.left; right: parent.right; top: field.bottom; topMargin: Theme.space4 }
                visible: list.visible
                textStyle: "caption"
                color: Theme.textMuted
                text: root.shelf.held !== "" ? root.shelf.held + (Updater.busy ? " Apps" : " Others") + " can be installed after it." : root.shelf.answered === "" ? "Installed from here. Updates come with those of Strix." : root.shelf.hits.length >= 60 ? "The best 60" : Words.many(root.shelf.hits.length, "app")
            }
            ListView {
                id: list
                // The pictures stand under the field, and the ground of a row around them
                anchors { left: parent.left; right: parent.right; top: what.bottom; bottom: parent.bottom; margins: -Theme.space3; topMargin: Theme.space2; bottomMargin: 0 }
                visible: root.shelf.hits.length > 0 && root.reading === "" && !empty.visible
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                T.ScrollBar.vertical: ScrollBar { parent: root; x: root.room + root.air - width; y: list.parent.y + list.y; height: list.height }
                keyNavigationEnabled: false
                // The rows beyond the edge exist already, so the arrows find them
                cacheBuffer: 600
                model: ScriptModel { values: root.shelf.hits; objectProp: "attr" }
                delegate: StrixAppStoreRow {
                    required property var modelData
                    width: ListView.view.width
                    app: modelData
                    installed: root.shelf.answered === ""
                    onOpened: keys => root.show(modelData.attr, keys)
                }
            }
            // The rows that will come, in their height
            WaitRows {
                anchors { left: parent.left; right: parent.right; top: field.bottom; topMargin: Theme.space4 }
                visible: root.reading !== ""
                text: root.reading
                rows: 7
                row: 62
            }
            BlankPage {
                id: empty
                visible: title !== ""
                y: field.height + Theme.space5
                // From one edge of the window to the other
                width: root.room
                reach: width + 2 * root.air
                sign: root.shelf.problem !== "" ? "network" : "search"
                title: root.reading !== "" ? ""
                    : root.shelf.problem !== "" ? (root.none ? "The list of the apps could not be fetched" : "The store does not answer")
                    : root.none && root.words !== "" ? "This computer has no list of the apps yet"
                    : root.answered && root.shelf.hits.length === 0 ? (root.words === "" ? "Nothing installed from here yet" : "Nothing fits") : ""
                text: root.shelf.problem !== "" ? "Check the network and try again."
                    : root.none ? "It is about 10 MB and stays fresh by itself after that."
                    : root.words === "" ? "Type the name of an app, or what it should do." : "Try another word, best in English."
                action: root.shelf.problem !== "" ? "Try again" : root.none ? "Fetch it" : ""
                onTriggered: {
                    root.shelf.problem = ""
                    if (root.shelf.ready) root.shelf.fetch()
                    else { root.shelf.open = false; root.shelf.open = true }
                }
            }
        }

        Loader {
            id: page
            // Wider than what it holds, so that it does not cut off the ring of a button at its edge
            anchors { fill: parent; leftMargin: -Theme.space4; rightMargin: -Theme.space4 }
            active: root.attr !== ""
            // Another app is another page
            property string attr: root.attr
            onAttrChanged: if (attr !== "") { active = false; active = Qt.binding(() => root.attr !== "") }
            sourceComponent: StrixAppStoreApp { attr: page.attr; edge: root.room + root.air + Theme.space4; onLeave: root.app.go("store") }
        }
    }
}
