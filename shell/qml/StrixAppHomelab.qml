// The homelab in the Strix app: the machines with what the monitoring says of them, the
// repositories on Forgejo with what happened in them, and what the staff said.
import QtQuick
import Quickshell
import Strix

Item {
    id: root

    property var app
    property bool shown: false
    /// Why the machines cannot be read, or ""
    readonly property string why: store ? store.trouble.homelab || "" : ""
    readonly property var store: app ? app.store : null
    readonly property int view: !app ? 0 : ({ git: 1, staff: 2 })[app.view] || 0
    readonly property var views: ["", "git", "staff"]
    /// It is seen and knows where to ask
    readonly property bool live: shown && store !== null
    onLiveChanged: ask()
    onViewChanged: ask()
    function ask() { if (!live) return; if (view === 0) store.loadMachines(); else if (view === 1) store.loadRepos(); else store.loadMessages() }

    PageHead {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.space4 }
        reading: "Homelab"
        caption: {
            if (!root.store) return ""
            const n = s => root.store.machines.filter(m => root.store.health(m) === s).length
            return n("up") + " machines run" + (n("down") > 0 ? " · " + n("down") + " down" : "") + (n("planned") > 0 ? " · " + n("planned") + " planned" : "")
        }
        aside: Segmented { model: ["Machines", "Git", "Staff"]; currentIndex: root.view; onActivated: index => root.app.go("homelab", root.views[index]) }
    }

    // ------------------------------------------------------------------ Machines
    Surface {
        visible: root.view === 0
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space4 }
        elevation: "none"
        EmptyState {
            visible: !!root.store && root.store.machines.length === 0 && (root.store.counted || root.why !== "")
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.space5, 440)
            title: root.why !== "" ? "The machines cannot be read now." : "No machine is known yet."
            text: root.why !== "" ? root.why : "They come from the inventory of StrixLAB once it is deployed."
            action: root.why !== "" ? "Try again" : ""
            onTriggered: root.store.loadMachines()
        }
        Table {
            id: machines
            visible: !!root.store && root.store.machines.length > 0
            anchors { fill: parent; margins: Theme.space3 }
            readonly property bool full: width > 760
            columns: [{ title: "Machine", role: "name", mono: true, width: 130 }, { title: "State", role: "state", width: 100 }, { title: "Network", role: "net", fill: true }]
                .concat(full ? [{ title: "Address", role: "address", mono: true, width: 120 }] : [])
                .concat([{ title: "CPU", role: "cpu", sort: "cpuN", numeric: true, width: 64 }, { title: "Memory", role: "mem", sort: "memN", numeric: true, width: 76 }, { title: "Disk", role: "disk", sort: "diskN", numeric: true, width: 64 }])
                .concat(full ? [{ title: "Up for", role: "up", sort: "upN", numeric: true, width: 90 }] : [])
            sortRole: "name"
            model: !root.store ? [] : root.store.machines.map(m => {
                const w = m.monitoring || {}, pc = v => v === null || v === undefined ? "" : Math.round(v) + " %", d = Math.floor((w.uptime || 0) / 86400)
                return { key: m.key, name: (m.data || {}).name || m.title, state: root.store.health(m), net: (m.data || {}).vlan || "", address: (m.data || {}).address || "",
                    cpu: pc(w.cpu), cpuN: w.cpu || 0, mem: pc(w.memory), memN: w.memory || 0, disk: pc(w.disk), diskN: w.disk || 0, up: !w.uptime ? "" : d > 0 ? d + " d" : Math.round(w.uptime / 3600) + " h", upN: w.uptime || 0 }
            })
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus && currentIndex < 0) currentIndex = 0
            Keys.onDownPressed: event => { if (currentIndex < rows.length - 1) currentIndex++; else event.accepted = false }
            Keys.onUpPressed: event => { if (currentIndex > 0) currentIndex--; else event.accepted = false }
            Keys.onReturnPressed: if (current) activated(current)
            /// The row of the thing that is open beside the list
            function sync() { currentIndex = rows.findIndex(r => r.key === root.app.item) }
            onRowsChanged: Qt.callLater(sync)
            Connections { target: root.app || null; function onItemChanged() { Qt.callLater(machines.sync) } }
            // A row that is picked opens; one the list picks by itself does not
            HoverHandler { id: near }
            onCurrentChanged: if (current && near.hovered) Qt.callLater(root.app.show, current.key)
        }
    }

    // ------------------------------------------------------------------ Git
    property string repo: ""
    property var told: null
    onRepoChanged: { told = null; if (repo !== "") { const asked = repo; store.call("repo", { repo: repo }, r => { if (asked === root.repo) root.told = r }) } }
    Item {
        visible: root.view === 1
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space4 }
        Surface {
            id: repos
            width: Math.max(230, parent.width * 0.32)
            height: parent.height
            elevation: "none"
            inset: Theme.space2
            ListView {
                // The arrows go from row to row by the window (StrixAppWindow)
                keyNavigationEnabled: false
                anchors { fill: parent; margins: repos.inset }
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: root.store ? root.store.repos : []
                delegate: ListRow {
                    required property var modelData
                    width: ListView.view.width
                    iconName: "git-commit-horizontal"
                    text: modelData.name
                    detail: root.store.ago(modelData.updated)
                    selected: root.repo === modelData.name
                    onClicked: root.repo = modelData.name
                }
            }
            Label { visible: !!root.store && root.store.repos.length === 0; anchors.centerIn: parent; width: parent.width - 2 * Theme.space4; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; textStyle: "caption"; color: Theme.textMuted; text: root.store ? root.store.trouble.git || "Asking Forgejo …" : "" }
        }
        Surface {
            anchors { left: repos.right; leftMargin: Theme.space3; right: parent.right; top: parent.top; bottom: parent.bottom }
            elevation: "none"
            EmptyState { visible: root.repo === ""; anchors.centerIn: parent; width: Math.min(parent.width - 2 * Theme.space5, 400); title: "Pick a repository."; text: "Its last commits, what waits to be merged and how its checks went." }
            Label { visible: root.repo !== "" && root.told === null; anchors.centerIn: parent; color: Theme.textMuted; text: root.store ? root.store.trouble.repo || "Asking Forgejo …" : "" }
            Flickable {
                visible: root.told !== null
                anchors { fill: parent; margins: Theme.space4 }
                contentHeight: about.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: about
                    width: parent.width
                    spacing: Theme.space2
                    Item {
                        width: parent.width
                        height: Theme.control
                        Label { anchors.verticalCenter: parent.verticalCenter; textStyle: "title"; text: root.repo }
                        Button { anchors { right: parent.right; verticalCenter: parent.verticalCenter } variant: "quiet"; iconName: "arrow-up-right"; text: "Forgejo"; onClicked: Quickshell.execDetached(["xdg-open", "https://git.strix-lab.ch/" + root.repo]) }
                    }
                    Group { title: "Waits to be merged"; none: "Nothing."; rows: root.told ? root.told.pulls.map(p => ({ icon: "git-commit-horizontal", text: "#" + p.number + " " + p.title, note: p.author + ", " + root.store.ago(p.updated) })) : [] }
                    Group { title: "Checks"; none: "None ran yet."; rows: root.told ? root.told.runs.slice(0, 6).map(r => ({ icon: r.status === "success" ? "circle-check" : r.status === "failure" ? "circle-x" : "clock", text: r.name + (r.title ? ": " + r.title : ""), note: [r.status, root.store.ago(r.started)].filter(s => s).join(", "), bad: r.status === "failure" })) : [] }
                    Group { title: "Commits"; none: "None."; rows: root.told ? root.told.commits.map(c => ({ icon: "git-commit-horizontal", text: c.message, note: c.author + ", " + root.store.ago(c.date) })) : [] }
                }
            }
        }
    }
    component Group: Column {
        id: group
        property string title
        property string none
        property var rows: []
        width: parent ? parent.width : 0
        topPadding: Theme.space3
        Label { bottomPadding: Theme.space1; textStyle: "caption"; font.weight: Font.DemiBold; color: Theme.textMuted; text: group.title }
        Rectangle { width: parent.width; height: Theme.lineHair; color: Theme.border }
        Label { visible: group.rows.length === 0; topPadding: Theme.space2; color: Theme.textFaint; text: group.none }
        Repeater {
            model: group.rows
            Item {
                id: one
                required property var modelData
                width: group.width
                height: Theme.control
                Icon { id: sign; anchors.verticalCenter: parent.verticalCenter; name: one.modelData.icon; color: one.modelData.bad ? Theme.error : Theme.textMuted }
                Label { anchors { left: sign.right; leftMargin: Theme.space2; right: by.left; rightMargin: Theme.space3; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; text: one.modelData.text }
                Label { id: by; anchors { right: parent.right; verticalCenter: parent.verticalCenter } textStyle: "caption"; color: one.modelData.bad ? Theme.error : Theme.textFaint; text: one.modelData.note }
            }
        }
    }

    // ------------------------------------------------------------------ Staff
    Surface {
        visible: root.view === 2
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Theme.space4 }
        elevation: "none"
        ListView {
            // The arrows go from row to row by the window (StrixAppWindow)
            keyNavigationEnabled: false
            anchors { fill: parent; margins: Theme.space4 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            spacing: Theme.space4
            model: root.store ? root.store.messages : []
            delegate: StrixAppMessage { required property var modelData; width: Math.min(ListView.view.width, 760); app: root.app; message: modelData }
        }
        EmptyState { visible: !!root.store && root.store.messages.length === 0; anchors.centerIn: parent; width: Math.min(parent.width - 2 * Theme.space5, 400); title: "The staff is quiet."; text: "What GLaDOS, the cores and the turrets report lands here." }
    }
}
