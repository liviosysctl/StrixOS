// The page of Settings that is open: a strip with the way back, what runs in the terminal and the
// way out, and under it the page in one column of a readable width, which scrolls. Pages are made
// when they are first shown and stay for as long as the window does.
import QtQuick
import QtQuick.Templates as T
import QtQuick.Window
import Strix

Item {
    id: root

    /// The scope of Settings (Settings.qml)
    required property var settings
    readonly property var about: SettingsIndex.find(root.settings.page)
    /// The page on screen, null until it is made
    property Item page: null
    /// The widest a page gets: a switch stays near its words
    readonly property int measure: 820
    /// What scrolls: the title and the page
    readonly property alias column: column
    readonly property real end: Math.max(0, flick.contentHeight - flick.height)

    function slide(y) {
        glide.stop()
        glide.from = flick.contentY
        glide.to = Math.max(0, Math.min(root.end, y))
        glide.start()
    }
    /// A screen further down or up
    function turn(way) { root.slide(flick.contentY + way * (flick.height - Theme.space7)) }
    /// Brings `item` into sight, with some of what stands around it
    function reveal(item) {
        const top = item.mapToItem(column, 0, 0).y
        const air = Theme.space7
        if (top - air < flick.contentY) root.slide(top - air)
        else if (top + item.height + air > flick.contentY + flick.height) root.slide(top + item.height + air - flick.height)
    }
    function inPage(item) {
        for (let p = item; p; p = p.parent) if (p === column) return true
        return false
    }
    // The keyboard walks on: the page follows it. Not where the focus only fell to, because what had
    // it is gone from the page
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: {
        const at = root.focused
        if (at && root.inPage(at) && (at.visualFocus || at.cursorPosition !== undefined)) {
            stay.stop()
            root.reveal(at)
        }
    }

    /// The row of that address on the page, among what shows
    function find(item, row) {
        for (const c of item.children) {
            if (!c.visible) continue
            if (c.row === row || c.standsFor && c.standsFor.indexOf(row) >= 0) return c
            const found = root.find(c, row)
            if (found) return found
        }
        return null
    }

    /// Whether that row stands in sight, at least where it begins
    function shows(row) {
        const item = root.page && row !== "" ? root.find(root.page, row) : null
        const top = item ? item.mapToItem(flick, 0, 0).y : -1
        return top >= 0 && top + Math.min(item.height, Theme.space7) <= flick.height
    }

    // ------------------------------------------------ going to a page and a row
    property string last: ""
    property var places: ({})
    Connections {
        target: root.settings
        function onAskedChanged() { root.arrive() }
    }
    Component.onCompleted: root.arrive()
    function arrive() {
        const now = root.settings.page
        glide.stop()
        stay.stop()
        if (now !== root.last) {
            root.places[root.last] = flick.contentY
            root.last = now
            // Back at a page, it stands where it was left
            flick.contentY = root.settings.returning ? root.places[now] || 0 : 0
            enter.restart()
        } else if (root.settings.row === "") {
            // Asked for again from outside: from the top
            flick.contentY = 0
        }
        if (root.settings.row !== "") { seek.tries = 0; seek.restart() }
        else seek.stop()
    }
    // A page may read what it shows first: the row is looked for until it is there
    Timer {
        id: seek
        property int tries: 0
        interval: 80
        repeat: true
        onTriggered: {
            tries += 1
            const row = root.page && root.settings.row !== "" ? root.find(root.page, root.settings.row) : null
            if (row && row.height > 0 && tries > 2) {
                stop()
                stay.restart()
                stay.row = row
                stay.approach()
                row.flash()
                root.settings.lit = root.settings.row
            } else if (tries > 50) {
                stop()
            }
        }
    }
    // Rows above it may come later, or the page is not laid out yet on a machine that is busy: it
    // stays with the row while the page still grows, unless somebody scrolls
    Timer {
        id: stay
        property Item row: null
        interval: 2000
        function approach() {
            if (!running || !row) return
            root.slide(row.mapToItem(column, 0, 0).y - Math.max(Theme.space7, (flick.height - row.height) / 3))
        }
        onRunningChanged: if (!running) row = null
    }
    Connections {
        target: flick
        function onContentHeightChanged() { Qt.callLater(stay.approach) }
        function onMovementStarted() { stay.stop() }
    }
    ParallelAnimation {
        id: enter
        NumberAnimation { target: shift; property: "y"; from: Theme.reducedMotion ? 0 : Theme.space3; to: 0; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        NumberAnimation { target: column; property: "opacity"; from: 0; to: 1; duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    }
    NumberAnimation {
        id: glide
        target: flick
        property: "contentY"
        duration: Theme.durBase
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeOut
    }

    // ------------------------------------------------ the strip
    Item {
        id: strip
        width: parent.width
        height: Theme.space7

        IconButton {
            id: back
            anchors.verticalCenter: parent.verticalCenter
            visible: root.settings.trail.length > 0
            iconName: "chevron-left"
            Accessible.name: "Back"
            onClicked: root.settings.back()
            ToolTip { text: "Back"; visible: back.hovered; y: back.height + Theme.space1 }
        }
        // The name of the page once its title is scrolled away, or what runs in the terminal
        Label {
            visible: !work.visible
            anchors.centerIn: parent
            textStyle: "label"
            text: root.about.title
            opacity: flick.contentY > head.height ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        }
        Row {
            id: work
            visible: root.settings.busy
            anchors.centerIn: parent
            spacing: Theme.space2
            Icon { name: "square-terminal"; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter }
            Label { textStyle: "caption"; color: Theme.textMuted; text: root.settings.task + ": see the terminal"; anchors.verticalCenter: parent.verticalCenter }
        }
        IconButton {
            id: close
            anchors.right: parent.right
            anchors.rightMargin: Theme.space3
            anchors.verticalCenter: parent.verticalCenter
            iconName: "x"
            Accessible.name: "Close"
            onClicked: root.settings.open = false
            ToolTip { text: "Close"; visible: close.hovered; y: close.height + Theme.space1 }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: Theme.lineHair
            color: Theme.border
            opacity: flick.contentY > 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
        }
    }

    // ------------------------------------------------ the page
    Flickable {
        id: flick
        y: strip.height
        width: parent.width
        height: parent.height - y
        contentHeight: column.height + Theme.space6
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        T.ScrollBar.vertical: ScrollBar { }

        Column {
            id: column
            // Room at both sides for the focus ring and for the light of a row
            width: Math.min(root.measure, flick.width - 2 * Theme.space4)
            x: Math.round((flick.width - width) / 2)
            spacing: Theme.space6
            transform: Translate { id: shift }

            // The name of the page and how things stand, beside the sign of the page
            Item {
                id: head
                width: parent.width
                height: sign.visible ? Math.max(words.height, sign.height) : words.height
                WorkMark {
                    id: sign
                    visible: root.about.sign !== null
                    anchors.verticalCenter: parent.verticalCenter
                    width: 88
                    height: 88
                    sign: root.page && root.page.sign || root.about.sign || ""
                    working: !!root.page && root.page.working
                    share: root.page ? root.page.share : -1
                    bad: !!root.page && root.page.failed
                }
                Column {
                    id: words
                    anchors.verticalCenter: parent.verticalCenter
                    x: sign.visible ? sign.width + Theme.space4 : 0
                    width: parent.width - x - (aside.width > 0 ? aside.width + Theme.space4 : 0)
                    spacing: Theme.space1
                    Label { width: parent.width; textStyle: "title-lg"; text: root.page && root.page.title || root.about.title; elide: Text.ElideRight }
                    Label { visible: text !== ""; width: parent.width; color: Theme.textMuted; text: root.page ? root.page.status : ""; elide: Text.ElideRight }
                }
                Loader {
                    id: aside
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    sourceComponent: root.page && root.page.aside || null
                }
            }

            Repeater {
                model: [SettingsIndex.home].concat(SettingsIndex.pages)
                Loader {
                    id: one
                    required property var modelData
                    readonly property bool shown: root.settings.page === modelData.id
                    visible: shown
                    width: column.width
                    function look() {
                        if (!shown) return
                        if (!item) setSource(modelData.file, { settings: root.settings, width: width })
                        root.page = item
                    }
                    onShownChanged: look()
                    Component.onCompleted: look()
                    onLoaded: {
                        item.width = Qt.binding(() => one.width)
                        item.active = Qt.binding(() => root.settings.open && one.shown)
                        if (shown) root.page = item
                    }
                }
            }
        }
    }
}
