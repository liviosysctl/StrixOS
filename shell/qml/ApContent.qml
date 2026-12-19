// What a tile of Aperture shows (Aperture.qml), by its kind. The same content serves the tile on
// the grid and its detail: on the grid it shows as many rows as its size holds and more as it
// grows (a size is never just a bigger picture of the smaller one), in the detail everything,
// with what can be done there (a new to-do, acknowledging the staff).
//   glados  the summary, the field that asks GLaDOS, her answer and what waits for a yes
//   todos   the open to-dos; a tick closes one
//   today   today's appointments, in the detail the next seven days
//   system  processor, memory and disk of this machine
//   staff   the messages of the staff not acknowledged yet
//   board   a plate GLaDOS put there (board_put): list, days, item, search, staff, text
import QtQuick
import Strix

Item {
    id: root

    /// Aperture: the data and what can be done with it
    required property var ap
    required property var tile
    property bool detail: false
    /// The height of one row of a list
    readonly property int rowHeight: Theme.control
    /// How many rows the tile holds now
    readonly property int fits: Math.max(1, Math.floor(height / rowHeight))
    readonly property string kind: tile.kind

    function cut(list, room) { return detail ? list : list.slice(0, Math.max(0, room)) }

    // The rows of a board plate, fetched for it
    property var plateRows: []
    function loadPlate() {
        if (kind !== "board" || !tile.plate) return
        ap.plateRows(tile.plate, detail, rows => root.plateRows = rows)
    }
    Component.onCompleted: loadPlate()
    Connections {
        target: root.ap
        function onRefreshed() { root.loadPlate() }
    }

    // ------------------------------------------------------------------ one row of a list
    component Line: Item {
        id: line
        property string code
        property string text
        property string end
        property bool check: false
        property bool now: false
        signal ticked()
        width: parent ? parent.width : 0
        height: root.rowHeight
        CheckBox {
            id: box
            visible: line.check
            anchors.verticalCenter: parent.verticalCenter
            onToggled: if (checked) line.ticked()
        }
        Label {
            id: codeLabel
            visible: line.code !== ""
            x: line.check ? box.width + Theme.space2 : 0
            width: visible ? 64 : 0
            anchors.verticalCenter: parent.verticalCenter
            textStyle: "code"
            color: line.now ? Theme.accent : Theme.textMuted
            text: line.code
        }
        Label {
            x: (line.check ? box.width + Theme.space2 : 0) + (codeLabel.visible ? codeLabel.width + Theme.space2 : 0)
            width: parent.width - x - endLabel.width - Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            color: line.now ? Theme.accent : Theme.text
            text: line.text
        }
        Label {
            id: endLabel
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            textStyle: "caption"
            color: Theme.textFaint
            text: line.end
        }
    }
    component Quiet: Label {
        width: parent ? parent.width : 0
        height: root.rowHeight
        verticalAlignment: Text.AlignVCenter
        color: Theme.textFaint
        wrapMode: Text.WordWrap
    }

    Flickable {
        anchors.fill: parent
        contentHeight: column.height
        clip: true
        interactive: root.detail && contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            width: parent.width
            spacing: 0

            // ---------------------------------------------------------- GLaDOS
            Loader {
                active: root.kind === "glados"
                visible: active
                width: parent.width
                sourceComponent: Column {
                    spacing: Theme.space2
                    Label {
                        width: parent.width
                        textStyle: root.tile.h >= 3 || root.detail ? "heading" : "body"
                        wrapMode: Text.WordWrap
                        text: root.ap.greeting
                    }
                    Label {
                        width: parent.width
                        color: Theme.textMuted
                        wrapMode: Text.WordWrap
                        text: root.ap.summary
                    }
                    TextField {
                        id: askField
                        width: parent.width
                        placeholderText: root.ap.thinking ? "GLaDOS thinks …" : "Ask GLaDOS"
                        enabled: !root.ap.thinking
                        onAccepted: { if (text.trim() !== "") { root.ap.say(text.trim()); text = "" } }
                        Connections {
                            target: root.ap
                            function onAskRequested() { if (!root.detail) askField.field.forceActiveFocus() }
                        }
                    }
                    Label {
                        visible: root.ap.reply !== ""
                        width: parent.width
                        wrapMode: Text.WordWrap
                        maximumLineCount: root.detail ? 400 : Math.max(1, root.fits - 4)
                        elide: Text.ElideRight
                        text: root.ap.reply
                    }
                    Row {
                        visible: root.ap.pending.length > 0
                        spacing: Theme.space2
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.accent
                            text: "Waits for your yes: " + root.ap.pending.map(p => p.summary).join("; ")
                        }
                        Button { text: "Deny"; variant: "quiet"; onClicked: root.ap.decide(false) }
                        Button { text: "Approve"; variant: "primary"; onClicked: root.ap.decide(true) }
                    }
                }
            }

            // ---------------------------------------------------------- To-dos
            Repeater {
                model: root.kind === "todos" ? root.cut(root.ap.todos, root.fits - (root.detail ? 0 : 1)) : []
                Line {
                    required property var modelData
                    check: true
                    text: modelData.title
                    end: modelData.due ? Qt.formatDateTime(new Date(modelData.due), "d MMM") : ""
                    onTicked: root.ap.tick(modelData)
                }
            }
            Quiet {
                visible: root.kind === "todos" && root.ap.todos.length === 0
                text: root.ap.signedIn ? "Nothing open." : "Signed out."
            }
            Quiet {
                visible: root.kind === "todos" && !root.detail && root.ap.todos.length > root.fits - 1
                text: "+ " + (root.ap.todos.length - (root.fits - 1)) + " more"
            }
            TextField {
                visible: root.kind === "todos" && root.detail
                width: parent.width
                placeholderText: "A new to-do"
                onAccepted: { if (text.trim() !== "") { root.ap.addTodo(text.trim()); text = "" } }
            }

            // ---------------------------------------------------------- Today / the week
            Repeater {
                model: root.kind === "today" ? root.cut(root.detail ? root.ap.week : root.ap.today, root.fits) : []
                Line {
                    required property var modelData
                    code: modelData.all_day ? "all day" : Qt.formatDateTime(new Date(modelData.starts_at || modelData.due), root.detail ? "ddd HH:mm" : "HH:mm")
                    text: modelData.title
                    end: modelData.ends_at && !modelData.all_day && !root.detail ? "until " + Qt.formatDateTime(new Date(modelData.ends_at), "HH:mm") : ""
                    now: !modelData.all_day && !!modelData.starts_at && new Date(modelData.starts_at) <= root.ap.now
                        && (!modelData.ends_at || new Date(modelData.ends_at) > root.ap.now)
                }
            }
            Quiet {
                visible: root.kind === "today" && (root.detail ? root.ap.week : root.ap.today).length === 0
                text: root.ap.signedIn ? (root.detail ? "Nothing in the next seven days." : "Nothing in the calendar today.") : "Signed out."
            }

            // ---------------------------------------------------------- This machine
            Loader {
                active: root.kind === "system"
                visible: active
                width: parent.width
                sourceComponent: Grid {
                    id: numbers
                    // Side by side while it is wide, one below the other when it is narrow and tall
                    readonly property bool tall: root.tile.w < 3 || root.detail
                    columns: tall ? 1 : 3
                    width: parent.width
                    rowSpacing: Theme.space2
                    columnSpacing: Theme.space3
                    Repeater {
                        model: [
                            { name: "Processor", value: root.ap.cpu, text: Math.round(root.ap.cpu * 100) + " %" },
                            { name: "Memory", value: root.ap.memShare, text: (root.ap.memUsed / 1073741824).toFixed(1) + " GiB" },
                            { name: "Disk", value: root.ap.disk, text: Math.round(root.ap.disk * 100) + " %" }
                        ]
                        Column {
                            required property var modelData
                            width: numbers.tall ? numbers.width : (numbers.width - 2 * numbers.columnSpacing) / 3
                            spacing: Theme.space1
                            Label { textStyle: "caption"; color: Theme.textMuted; text: modelData.name }
                            Label { textStyle: root.tile.h >= 2 ? "value" : "body"; text: modelData.text }
                            Rectangle {
                                visible: root.tile.h >= 2 || root.detail
                                width: parent.width
                                height: 4
                                radius: 2
                                color: Theme.surfaceSunken
                                Rectangle {
                                    width: parent.width * Math.min(1, modelData.value)
                                    height: parent.height
                                    radius: 2
                                    color: modelData.value > 0.85 ? Theme.warning : Theme.accent
                                    Behavior on width { NumberAnimation { duration: Theme.durBase } }
                                }
                            }
                        }
                    }
                }
            }

            // ---------------------------------------------------------- The staff
            Repeater {
                model: root.kind === "staff" ? root.cut(root.ap.staff, root.fits) : []
                Item {
                    required property var modelData
                    width: column.width
                    height: root.detail ? Math.max(root.rowHeight, message.implicitHeight + Theme.space2) : root.rowHeight
                    Label {
                        id: who
                        width: 88
                        anchors.verticalCenter: root.detail ? undefined : parent.verticalCenter
                        textStyle: "caption"
                        color: modelData.channel === "anger" || modelData.channel === "turrets" ? Theme.error : Theme.accent
                        text: root.ap.names[modelData.channel] || modelData.channel || ""
                        elide: Text.ElideRight
                    }
                    Label {
                        id: message
                        x: who.width + Theme.space2
                        width: parent.width - x - (ack.visible ? ack.width + Theme.space2 : 0)
                        anchors.verticalCenter: root.detail ? undefined : parent.verticalCenter
                        wrapMode: root.detail ? Text.WordWrap : Text.NoWrap
                        elide: root.detail ? Text.ElideNone : Text.ElideRight
                        text: modelData.text
                    }
                    IconButton {
                        id: ack
                        visible: root.detail
                        anchors.right: parent.right
                        iconName: "check"
                        onClicked: root.ap.ack(modelData)
                    }
                }
            }
            Quiet {
                visible: root.kind === "staff" && root.ap.staff.length === 0
                text: root.ap.signedIn ? "The staff is quiet." : "Signed out."
            }

            // ---------------------------------------------------------- A plate of GLaDOS
            Label {
                visible: root.kind === "board" && !!root.tile.plate && (root.tile.plate.kind === "text" || root.tile.plate.kind === "item")
                width: parent.width
                wrapMode: Text.WordWrap
                maximumLineCount: root.detail ? 400 : Math.max(1, Math.floor(root.height / 20))
                elide: Text.ElideRight
                text: !root.tile.plate ? "" : root.tile.plate.kind === "text" ? root.tile.plate.arg
                    : (root.plateRows.length > 0 ? (root.plateRows[0].body || root.plateRows[0].text) : "")
            }
            Repeater {
                model: root.kind === "board" && root.tile.plate && root.tile.plate.kind !== "text" && root.tile.plate.kind !== "item"
                    ? root.cut(root.plateRows, root.fits) : []
                Line {
                    required property var modelData
                    check: !!modelData.key && root.tile.plate.kind === "list"
                    code: modelData.code || ""
                    text: modelData.text
                    end: modelData.end || ""
                    onTicked: { root.ap.tick(modelData); root.plateRows = root.plateRows.filter(r => r.key !== modelData.key) }
                }
            }
            Quiet {
                visible: root.kind === "board" && !!root.tile.plate && root.tile.plate.kind !== "text" && root.tile.plate.kind !== "item" && root.plateRows.length === 0
                text: "Nothing here."
            }
        }
    }
}
