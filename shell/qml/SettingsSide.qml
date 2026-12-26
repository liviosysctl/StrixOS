// The left side of Settings: this machine (the first page), the search and the list of the pages.
// The search goes down to single rows: the search service answers (the same one as Super Space),
// without it the pages are looked through by name. Narrow, only the symbols show and the names open
// over the page while something is searched. A hair line parts it from the page.
import QtQuick
import Quickshell.Io
import Strix
import Strix.Shell

Item {
    id: root

    /// The scope of Settings (Settings.qml)
    required property var settings
    property bool narrow: false
    /// The room it takes beside the page
    readonly property int inset: Theme.space3
    readonly property int whole: 288
    readonly property real rest: root.narrow ? Theme.control + 2 * root.inset : root.whole
    readonly property bool named: !root.narrow || root.searching
    readonly property bool searching: finder.field.activeFocus || finder.text !== ""
    /// What the search found: { title, page, row, icon, where }
    property var hits: []
    property int at: 0
    /// The search was left: the keyboard goes back to the window
    signal released()

    width: root.named ? root.whole : root.rest

    /// Starts the search, with what was typed already
    function search(typed) {
        finder.field.forceActiveFocus()
        finder.text = finder.text + typed
    }
    /// Out of the search, empty
    function leave() {
        if (!root.searching) return
        finder.text = ""
        finder.field.focus = false
        root.released()
    }
    /// The page before or after the one that is open, in the order of the list
    function step(way) {
        const all = [SettingsIndex.home].concat(SettingsIndex.pages)
        const next = all.findIndex(p => p.id === root.settings.page) + way
        if (next >= 0 && next < all.length) root.settings.walk(all[next].id)
    }

    function local(text) {
        const t = text.toLowerCase()
        return SettingsIndex.pages.filter(p => (p.title + " " + p.about + " " + p.id).toLowerCase().indexOf(t) >= 0)
            .map(p => ({ title: p.title, page: p.id, row: "", icon: p.icon, where: p.about }))
    }
    function look() {
        const text = finder.text.trim()
        root.at = 0
        if (text === "") { root.hits = []; return }
        if (!service.connected) { root.hits = root.local(text); return }
        service.call("query", { text: text, filter: "setting", limit: 24 }, r => {
            if (finder.text.trim() !== text) return
            const seen = {}
            root.hits = ((r && r.results) || []).map(h => {
                const at = String(h.id).replace(/^setting:/, "").split("/")
                const page = SettingsIndex.find(SettingsIndex.moved[at.join("/")] || at[0])
                return { title: h.title, page: page.id, row: at[1] || "", icon: page.icon, where: at[1] ? page.title : page.about }
            }).filter(h => h.page !== "home" && !seen[h.page + h.row] && (seen[h.page + h.row] = true))
                .map((h, i) => Object.assign(h, { order: root.rank(h, text) * 100 + i })).sort((a, b) => a.order - b.order).slice(0, 12)
        })
    }
    /// What says the words themselves comes before what only sounds like them (the service forgives
    /// typing mistakes)
    function rank(hit, text) {
        const t = text.toLowerCase(), title = hit.title.toLowerCase()
        return title.startsWith(t) ? 0 : title.indexOf(" " + t) >= 0 ? 1 : hit.where.toLowerCase().indexOf(t) >= 0 ? 2 : 3
    }
    function take(hit) {
        if (!hit) return
        root.settings.go(hit.page, hit.row)
        root.leave()
    }

    Backend { id: service; service: "search"; onFailed: root.hits = root.local(finder.text.trim()) }

    property string host: ""
    FileView { path: "/etc/hostname"; printErrors: false; onLoaded: root.host = text().trim() }

    // Narrow, the names lie over the page: nothing blurs it under them, so they bring their ground
    Rectangle { visible: root.narrow && root.searching; anchors.fill: parent; color: Theme.background }
    Rectangle { anchors.right: parent.right; width: Theme.lineHair; height: parent.height; color: Theme.alpha(Theme.text, 0.05) }

    Column {
        id: top
        x: root.inset
        y: root.inset
        width: root.width - 2 * root.inset
        spacing: Theme.space2

        SettingsMachine {
            width: parent.width
            named: root.named
            host: root.host
            version: root.settings.version
            chosen: root.settings.page === "home" && !root.searching
            onClicked: { root.settings.go("home", ""); root.leave() }
        }
        IconButton {
            visible: !root.named
            iconName: "search"
            Accessible.name: "Search settings"
            onClicked: root.search("")
        }
        SearchField {
            id: finder
            visible: root.named
            width: parent.width
            soft: true
            placeholderText: "Search settings"
            onTextChanged: root.look()
            onAccepted: root.take(root.hits[root.at])
            Keys.onDownPressed: if (root.hits.length > 0) root.at = Math.min(root.at + 1, root.hits.length - 1); else root.leave()
            Keys.onUpPressed: root.at = Math.max(root.at - 1, 0)
            KeyCaps { visible: finder.text === ""; keys: "Ctrl F"; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    Flickable {
        id: list
        x: root.inset
        y: top.y + top.height + Theme.space2
        width: root.width - 2 * root.inset
        height: root.height - y - root.inset
        contentHeight: finder.text !== "" ? found.height : pages.height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        clip: interactive

        SettingsList {
            id: pages
            visible: finder.text === ""
            width: parent.width
            named: root.named
            room: list.height
            page: root.settings.page
            onChosen: id => { root.settings.go(id, ""); root.leave() }
            // The page that is open stays in sight, also when the keyboard walks to it
            onSpot: (y, height) => {
                if (y < list.contentY) list.contentY = y
                else if (y + height > list.contentY + list.height) list.contentY = y + height - list.height
            }
        }

        Column {
            id: found
            visible: finder.text !== ""
            width: parent.width
            Repeater {
                model: root.hits
                SettingsHit {
                    required property var modelData
                    required property int index
                    width: found.width
                    hit: modelData
                    chosen: index === root.at
                    onClicked: root.take(modelData)
                }
            }
            Label {
                visible: root.hits.length === 0
                x: Theme.space2
                topPadding: Theme.space2
                width: parent.width - 2 * x
                textStyle: "caption"
                color: Theme.textMuted
                wrapMode: Text.WordWrap
                text: "Nothing found for “" + finder.text.trim() + "”. Try another word."
            }
        }
    }
}
