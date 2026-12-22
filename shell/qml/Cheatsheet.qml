// The cheat sheet (Super K, Cheatsheet in StrixUI): every key of the system in groups, read from
// the search service, which reads the same menu.toml the Hyprland bindings are made from.
// Typing filters by action or by keys; Esc clears and a second Esc closes.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Strix
import Strix.Shell

Scope {
    id: root

    property bool open: false
    property var rows: []
    property string filter: ""

    /// The keys of the shell's own panels. They are the same in all of them (WayOut, UndoLine) and
    /// no binding of Hyprland, so the service does not know them
    readonly property var within: [
        ["One step back", "Escape", "Then close"],
        ["Move through a list", "Arrows", ""],
        ["Next field or button", "Tab", ""],
        ["Do what is selected", "Return", ""],
        ["Remove the entry", "Delete", "Clipboard, notifications"],
        ["Undo a removal", "Ctrl Z", ""]
    ].map(row => ({ title: row[0], keys: row[1], target: row[2], group: "Inside a panel" }))

    /// The groups in `count` columns, in their order: a column ends once it holds its share of what
    /// is left, a heading weighing about two rows
    function split(groups, count) {
        const weight = g => g.rows.length + 2
        let left = groups.reduce((sum, g) => sum + weight(g), 0)
        const out = []
        let column = []
        let held = 0
        for (const g of groups) {
            const share = left / (count - out.length)
            if (column.length > 0 && out.length < count - 1 && held + weight(g) / 2 > share) {
                out.push(column)
                left -= held
                column = []
                held = 0
            }
            column.push(g)
            held += weight(g)
        }
        if (column.length > 0) out.push(column)
        return out
    }

    readonly property var groups: {
        const words = root.filter.toLowerCase().split(/\s+/).filter(w => w)
        const out = []
        // Behind the first group, Learn: they are of use everywhere
        const rest = Math.max(0, root.rows.findIndex(r => r.group !== root.rows[0].group))
        for (const r of root.rows.length > 0 ? root.rows.slice(0, rest).concat(root.within, root.rows.slice(rest)) : []) {
            const hay = (r.title + " " + r.keys + " " + r.group + " " + r.target).toLowerCase()
            if (!words.every(w => hay.indexOf(w) >= 0)) continue
            let g = out.find(x => x.name === r.group)
            if (!g) { g = { name: r.group, rows: [] }; out.push(g) }
            g.rows.push(r)
        }
        return out
    }

    function show() {
        root.open = true
        search.call("hotkeys", {}, r => root.rows = r || [])
    }

    Backend { id: search; service: "search" }

    IpcHandler {
        target: "cheatsheet"
        function toggle(): void { if (root.open) root.open = false; else root.show() }
        function isOpen(): bool { return root.open }
        function count(): int { return root.rows.length }
    }

    onOpenChanged: if (!open) { field.text = ""; scroll.contentY = 0 }
    // What is found starts at the top, not where the whole sheet was scrolled to
    onFilterChanged: scroll.contentY = 0

    Presence { id: presence; open: root.open }

    PanelWindow {
        id: overlay
        visible: presence.present
        WlrLayershell.namespace: "strix-cheatsheet"
        WlrLayershell.layer: WlrLayer.Overlay
        // Hyprland gives a layer the keyboard through a focus grab; a click outside ends it
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.alpha(Theme.scrim, Theme.scrim.a * presence.shown)

        MouseArea { anchors.fill: parent; onClicked: root.open = false }

        Surface {
            id: sheet
            // The sheet is cut in from the top, where it drops from, like an engraving; what stands on it follows the pointer
            stage: true
            Connections {
                target: presence
                function onOpenChanged() { if (presence.open) sheet.engraveFrom(0.5, 0) }
            }
            elevation: "panel"
            // Opening: drops 8px into place from 97% while the scrim fades (motion.md)
            opacity: presence.shown
            scale: 0.97 + 0.03 * presence.shown
            transformOrigin: Item.Top
            transform: Translate { y: -Theme.space2 * (1 - presence.shown) }
            width: Math.min(parent.width - Theme.space8 * 2, 1080)
            height: body.implicitHeight + 2 * Theme.space5
            anchors.centerIn: parent

            MouseArea { anchors.fill: parent }

            // More follows below: a click goes there, as Page Down does
            Icon {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.space1 }
                name: "chevron-down"
                hovered: down.hovered
                opacity: scroll.below ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: Theme.durFast } }
                HoverHandler { id: down; margin: Theme.space1; cursorShape: Qt.PointingHandCursor }
                TapHandler { margin: Theme.space1; onTapped: scroll.turn(scroll.height) }
            }

            Column {
                id: body
                x: Theme.space5
                y: Theme.space5
                width: parent.width - 2 * Theme.space5
                spacing: Theme.space4

                Row {
                    id: head
                    width: parent.width
                    spacing: Theme.space3
                    Label { textStyle: "title"; text: "Keys"; anchors.verticalCenter: parent.verticalCenter }
                    SearchField {
                        id: field
                        width: 280
                        placeholderText: "Filter"
                        onTextChanged: root.filter = text
                    }
                }

                Label {
                    visible: root.groups.length === 0
                    textStyle: "body"
                    color: Theme.textMuted
                    text: root.filter !== "" ? "No key does “" + root.filter + "”." : "One moment."
                }

                // What the groups are seen through while some of them are out of sight
                Item {
                    id: edges
                    visible: false
                    width: scroll.width
                    height: scroll.height
                    layer.enabled: scroll.layer.enabled
                    readonly property real fade: Theme.space6 / Math.max(1, height)
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: scroll.above ? "transparent" : "white" }
                            GradientStop { position: edges.fade; color: "white" }
                            GradientStop { position: 1 - edges.fade; color: "white" }
                            GradientStop { position: 1; color: scroll.below ? "transparent" : "white" }
                        }
                    }
                }
                // The groups scroll when they are taller than the screen (a small or scaled one)
                Flickable {
                    id: scroll
                    width: parent.width
                    height: Math.min(flow.implicitHeight,
                        overlay.height - Theme.space8 * 2 - Theme.space5 * 2 - head.height - body.spacing)
                    contentHeight: flow.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    function turn(by) { contentY = Math.max(0, Math.min(contentHeight - height, contentY + by)) }
                    // Where more follows, below or above, the rows fade towards that edge
                    readonly property bool below: contentY + height < contentHeight - 1
                    readonly property bool above: contentY > 1
                    layer.enabled: below || above
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: edges; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }

                    // Columns that fill from the top in the order of the sheet: a long group
                    // beside a short one leaves no hole under the short one
                    Row {
                        id: flow
                        width: scroll.width
                        spacing: Theme.space5
                        // Three columns, two where a row would get too narrow for its keys
                        readonly property int columns: width >= 960 ? 3 : 2
                        Repeater {
                            model: root.split(root.groups, flow.columns)
                            Column {
                                id: column
                                required property var modelData
                                width: (flow.width - Theme.space5 * (flow.columns - 1)) / flow.columns
                                spacing: Theme.space5
                                Repeater {
                                    model: column.modelData
                                    Column {
                                        id: group
                                        required property var modelData
                                        width: column.width
                                        spacing: Theme.space1
                                        Label { textStyle: "aside"; text: group.modelData.name }
                                        Repeater {
                                            model: group.modelData.rows
                                            KeyLine {
                                                required property var modelData
                                                width: group.width
                                                action: modelData.title
                                                // The heading says it already: "Window" under Windows
                                                target: modelData.scope === "picker" ? "In the theme picker"
                                                    : group.modelData.name.toLowerCase().startsWith(modelData.target.toLowerCase()) ? ""
                                                    : modelData.target
                                                keys: modelData.keys
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Up, Down and the page keys scroll; typing still goes to the filter
        Shortcut { sequence: "Down"; enabled: root.open; onActivated: scroll.turn(72) }
        Shortcut { sequence: "Up"; enabled: root.open; onActivated: scroll.turn(-72) }
        Shortcut { sequence: "PgDown"; enabled: root.open; onActivated: scroll.turn(scroll.height) }
        Shortcut { sequence: "PgUp"; enabled: root.open; onActivated: scroll.turn(-scroll.height) }

        WayOut {
            name: "cheatsheet"
            open: root.open
            windows: [overlay]
            first: field.field
            onAsked: root.show()
            onDismissed: root.open = false
        }
        StepBack { field: field.field }
    }
}
