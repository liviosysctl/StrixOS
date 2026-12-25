// Tickets and incidents in the Strix app. A ticket is work that takes more than one step or that
// someone else does: it goes from open over in progress and waiting to done, and can be drawn from
// one column to the next. An incident comes from an alarm; the same fault again counts on it.
import QtQuick
import Strix

Item {
    id: root

    property var app
    property bool shown: false
    readonly property var store: app ? app.store : null
    /// It is seen and knows where to ask
    readonly property bool live: shown && store !== null
    onLiveChanged: if (live) { store.loadTickets(); store.loadIncidents() }
    readonly property bool broken: !!app && app.view === "incidents"

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        reading: "Tickets"
        caption: {
            if (!root.store) return ""
            const open = root.store.tickets.filter(t => t.status !== "done").length, wrong = root.store.wrong.length
            return open + (open === 1 ? " ticket" : " tickets") + " in work, " + (wrong === 0 ? "no open incident" : wrong + (wrong === 1 ? " open incident" : " open incidents"))
        }
        aside: Segmented { model: ["Tickets", "Incidents"]; Binding on currentIndex { value: root.broken ? 1 : 0; restoreMode: Binding.RestoreNone } onActivated: index => root.app.go("tickets", index === 1 ? "incidents" : "") }
    }

    // ------------------------------------------------------------------ The board
    Item {
        id: board
        visible: !root.broken
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space5 }
        StrixAppAdd {
            id: field
            store: root.store
            width: Math.min(parent.width, widest)
            placeholderText: "A new ticket"
            make: text => ({ kind: "ticket", title: text })
            onMade: thing => { if (thing && thing.key) root.app.show(thing.key) }
        }
        Row {
            id: columns
            anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom; topMargin: Theme.space5 }
            spacing: Theme.space5
            Repeater {
                id: lanes
                model: root.store ? root.store.states.ticket : []
                Item {
                    id: lane
                    required property var modelData
                    readonly property var tickets: root.store.tickets.filter(t => t.status === modelData[0]).slice(0, modelData[0] === "done" ? 20 : 200)
                    property bool aimed: false
                    width: (columns.width - 3 * columns.spacing) / 4
                    height: columns.height
                    // Where a ticket that is carried would land
                    Rectangle { anchors { fill: parent; topMargin: rule.y } color: lane.aimed ? Theme.alpha(Theme.surfaceRaised, 0.6) : "transparent"; Behavior on color { ColorAnimation { duration: Theme.durFast } } }
                    Label { id: name; textStyle: "heading"; text: lane.modelData[1] }
                    Label { anchors { right: parent.right; baseline: name.baseline } textStyle: "caption"; color: Theme.textMuted; text: lane.tickets.length || "" }
                    Rectangle { id: rule; y: name.height + Theme.space2; width: parent.width; height: Theme.lineHair; color: lane.aimed ? Theme.accent : Theme.borderStrong }
                    Flickable {
                        // The light of a row reaches a little past its words
                        anchors { fill: parent; topMargin: rule.y + Theme.lineHair; leftMargin: -Theme.space2; rightMargin: -Theme.space2 }
                        contentHeight: cards.implicitHeight
                        clip: !lane.carries
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: cards
                            width: parent.width
                            Repeater {
                                model: lane.tickets
                                Item {
                                    id: card
                                    required property var modelData
                                    width: cards.width
                                    height: words.implicitHeight + 2 * Theme.space3
                                    z: grip.active ? 10 : 0
                                    // Only the one under the hand has an edge: it is carried to another column
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Theme.radiusMd
                                        color: grip.active || over.hovered || root.app.item === card.modelData.key ? Theme.surfaceRaised : "transparent"
                                        border { width: grip.active ? Theme.lineHair : 0; color: Theme.borderActive }
                                        Behavior on color { ColorAnimation { duration: Theme.durFast } }
                                    }
                                    Rectangle { visible: !grip.active; anchors.bottom: parent.bottom; x: Theme.space2; width: parent.width - 2 * x; height: Theme.lineHair; color: Theme.border }
                                    transform: Translate { x: grip.active ? grip.activeTranslation.x : 0; y: grip.active ? grip.activeTranslation.y : 0 }
                                    HoverHandler { id: over; cursorShape: grip.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
                                    TapHandler { onTapped: root.app.show(card.modelData.key) }
                                    StrixAppFocus { name: card.modelData.title; onPressed: root.app.show(card.modelData.key) }
                                    DragHandler {
                                        id: grip
                                        target: null
                                        /// The column the pointer is over
                                        function under() { const x = columns.mapFromItem(null, centroid.scenePosition.x, 0).x; return Math.max(0, Math.min(3, Math.floor(x / (lane.width + columns.spacing)))) }
                                        onCentroidChanged: if (active) for (let i = 0; i < 4; i++) lanes.itemAt(i).aimed = i === under() && lanes.itemAt(i) !== lane
                                        property int aim: -1
                                        onActiveTranslationChanged: if (active) aim = under()
                                        onActiveChanged: {
                                            lane.carries = active
                                            lane.z = active ? 5 : 0
                                            if (active) return
                                            for (let i = 0; i < 4; i++) lanes.itemAt(i).aimed = false
                                            // The card is made anew in its new column: what is needed is taken along
                                            const store = root.store, key = card.modelData.key, to = store.states.ticket[aim]
                                            if (!to || to[0] === card.modelData.status) return
                                            store.change(key, { status: to[0] })
                                            store.tickets = store.tickets.map(t => t.key === key ? Object.assign({}, t, { status: to[0] }) : t)
                                        }
                                    }
                                    Column {
                                        id: words
                                        x: Theme.space2
                                        y: Theme.space3
                                        width: parent.width - 2 * x
                                        spacing: Theme.space1
                                        Label { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 4; elide: Text.ElideRight; text: card.modelData.title }
                                        Flow {
                                            width: parent.width
                                            spacing: Theme.space3
                                            Label { textStyle: "caption"; color: Theme.textFaint; text: card.modelData.key }
                                            Label { visible: text !== ""; textStyle: "caption"; color: Theme.textFaint; text: (card.modelData.data || {}).assignee || "" }
                                            Label { textStyle: "caption"; color: Theme.textFaint; text: root.store.ago(card.modelData.updated_at) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    property bool carries: false
                    Label { visible: lane.tickets.length === 0; y: rule.y + Theme.space3; color: Theme.textMuted; text: ({ open: "Nothing waits to be started.", progress: "Nothing is in work.", waiting: "Nothing waits for anyone.", done: "Nothing is done yet." })[lane.modelData[0]]; width: parent.width; wrapMode: Text.WordWrap }
                }
            }
        }
    }

    // ------------------------------------------------------------------ The incidents
    Item {
        visible: root.broken
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space4 }
        EmptyState { visible: !!root.store && root.store.incidents.length === 0; anchors.centerIn: parent; width: Math.min(parent.width - 2 * Theme.space5, 440); title: "There are no incidents."; text: "Every alarm of the homelab becomes an incident here, with what it was and what fixed it." }
        Table {
            id: faults
            visible: !!root.store && root.store.incidents.length > 0
            height: parent.height
            width: Math.min(parent.width, 1100)
            columns: [{ title: "Key", role: "key", mono: true, width: 80 }, { title: "What", role: "title", fill: true }, { title: "State", role: "state", width: 100 },
                { title: "Times", role: "times", numeric: true, width: 70 }, { title: "Last seen", role: "last", sort: "at", width: 150 }]
            model: !root.store ? [] : root.store.incidents.map(i => ({ key: i.key, title: i.title, state: root.store.state("incident", i.status), times: (i.data || {}).occurrences || 1, at: (i.data || {}).last_seen || i.updated_at, last: root.store.when((i.data || {}).last_seen || i.updated_at, true) }))
            sortRole: "at"
            descending: true
            onActivated: row => root.app.show(row.key)
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus && currentIndex < 0) currentIndex = 0
            Keys.onDownPressed: event => { if (currentIndex < rows.length - 1) currentIndex++; else event.accepted = false }
            Keys.onUpPressed: event => { if (currentIndex > 0) currentIndex--; else event.accepted = false }
            Keys.onReturnPressed: if (current) activated(current)
            /// The row of the thing that is open beside the list
            function sync() { currentIndex = rows.findIndex(r => r.key === root.app.item) }
            onRowsChanged: Qt.callLater(sync)
            Connections { target: root.app || null; function onItemChanged() { Qt.callLater(faults.sync) } }
            // A row that is picked opens; one the list picks by itself does not
            HoverHandler { id: near }
            onCurrentChanged: if (current && near.hovered) Qt.callLater(root.app.show, current.key)
        }
    }
}
