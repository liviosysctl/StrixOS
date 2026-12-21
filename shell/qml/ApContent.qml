// What a note of the slide says (ApTile, ApSheet), by its kind, written and drawn as the
// investment slides of Aperture do it: the first words heavy and slanted, the text running on
// after them, and beside it a picture in three dimensions that carries the figures. From the
// signs of the test chambers it takes the rule it hangs under, the tall figures of a count and
// the row of square tiles that light for what applies (ApIcon). No frames, no plates, no
// tables. The same content serves the note on the slide and its detail: on the
// slide it shows as much as its room holds, in the detail everything, with what can be done.
//   todos     how many are open and which are due; each with its number, and the same number
//             on a box in the corridor that leads to the way out
//   today     the time, what runs or comes next as a sentence, and the day as a rail with a
//             block for every appointment; in the detail the next seven days
//   system    this machine lifted apart, with a leader from every part to how full it is
//   facility  how many machines in how many networks, and which are down; the building in
//             the middle of the slide is its picture. In the detail every machine.
//   staff     the newest message with the face of who wrote it, the ones before it below
//   board     a plate GLaDOS put there (board_put): list, days, item, search, staff, text
import QtQuick
import Quickshell.Widgets
import Aperture

Item {
    id: root

    /// The model of Aperture (ApModel): the data and what can be done with it
    required property var ap
    required property var tile
    property bool detail: false
    /// The room kept free at the end of the first line: the key that closes a detail stands there
    property real headRoom: 0
    /// The first words of the note were pressed: its detail is wanted
    signal expand()
    /// Where the leader of the note begins (to this machine in the building, to the building):
    /// a place in the note, or left of it where there is none; none while the note has not
    /// come on yet (see the rule below), so no leader hangs from a note that is not there
    readonly property point anchor: !detail && drawn >= 1 && body.item && body.item.anchor !== undefined && body.item.anchor.x >= 0
        ? Qt.point(body.item.anchor.x, body.y + body.item.anchor.y) : Qt.point(-1, -1)

    // ------------------------------------------------------------------ The rule of the sign
    // Every note on the slide hangs under a rule, as the signs of the test chambers set theirs:
    // a dark line across its width, with the words below it. When the sheet has come down
    // (ApStage.wave) the rule is drawn from the left and the note comes on under it as a sign
    // does: it flickers once and stands. Notes further right and lower come a little later.
    readonly property real ruleGap: detail ? 0 : ApStyle.px(16)
    readonly property bool lit: ApStage.wave >= 1
    /// How far the rule is drawn, and how much the note under it is lit
    property real drawn: lit ? 1 : 0
    property real glow: lit ? 1 : 0
    onLitChanged: {
        if (detail) return
        flicker.stop()
        drawn = 0
        glow = 0
        if (lit) flicker.start()
    }
    SequentialAnimation {
        id: flicker
        PauseAnimation { duration: Math.min(700, 45 * ((root.tile.x || 0) + 1.5 * (root.tile.y || 0))) }
        NumberAnimation { target: root; property: "drawn"; to: 1; duration: 260; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "glow"; to: 0.85; duration: 40 }
        NumberAnimation { target: root; property: "glow"; to: 0.12; duration: 50 }
        NumberAnimation { target: root; property: "glow"; to: 0.7; duration: 40 }
        NumberAnimation { target: root; property: "glow"; to: 0.3; duration: 70 }
        NumberAnimation { target: root; property: "glow"; to: 1; duration: 160; easing.type: Easing.OutCubic }
    }
    Rectangle {
        visible: !root.detail
        width: root.width * root.drawn
        height: Math.max(2, Math.round(2 * ApStyle.u))
        color: ApStyle.alpha(ApStyle.ink, 0.82)
    }
    /// How high everything it has to show is: the detail is as high as that
    readonly property real wanted: body.item ? body.item.implicitHeight : 0

    /// The height of one row of a list
    readonly property int rowHeight: ApStyle.px(detail ? 38 : 31)
    readonly property string kind: tile.kind

    function clock(iso) { return iso ? Qt.formatDateTime(new Date(iso), "HH:mm") : "" }
    /// A small number as a word, as a sentence wants it
    function words(n) {
        const w = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"]
        return n >= 0 && n <= 12 ? w[n] : String(n)
    }
    function lower(s) { return s.charAt(0).toLowerCase() + s.slice(1) }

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

    // ------------------------------------------------------------------ What the notes are made of
    // The head of a note: its first words open the detail
    component Head: ApNote {
        width: parent ? parent.width - root.headRoom : 0
        HoverHandler { enabled: !root.detail; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: !root.detail; onTapped: root.expand() }
    }
    // The head of a note that counts something, as the sign of a test chamber sets its number:
    // the count in two tall figures, and the words beside them (ApNote). Without a count (signed
    // out) the words stand alone. Its figures or its first words open the detail.
    component Sign: Item {
        id: sign
        /// The count, as two figures or more; empty for none
        property string figure: ""
        property alias lead: words.lead
        property alias said: words.said
        property alias alarm: words.alarm
        width: parent ? parent.width - root.headRoom : 0
        height: Math.max(count.visible ? count.y + count.baselineOffset + ApStyle.px(6) : 0, words.implicitHeight)
        ApText {
            id: count
            visible: sign.figure !== ""
            // The figures stand on the rule's distance below it, their tops level with the
            // first words' capitals
            y: -ApStyle.px(13)
            kind: "numeral"
            elide: Text.ElideNone
            text: sign.figure
        }
        ApNote {
            id: words
            x: count.visible ? count.width + ApStyle.px(12) : 0
            width: parent.width - x
        }
        HoverHandler { enabled: !root.detail; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: !root.detail; onTapped: root.expand() }
    }
    // A count as a chamber sets it: two figures at least
    function figures(n) { return n < 10 ? "0" + n : String(n) }
    // One row of a list
    component Line: Item {
        id: line
        property string code
        property string text
        property string end
        property bool check: false
        property bool now: false
        property color codeColor: ApStyle.inkSoft
        /// The room of the first two columns, where rows stand under each other as a list
        property real codeWidth: 0
        property real textWidth: 0
        signal ticked()
        width: parent ? parent.width : 0
        height: root.rowHeight
        // A tile of the sign: under the pointer it shows the tick it would get, pressed it lights
        ApIcon {
            id: box
            property bool done: false
            visible: line.check
            anchors.verticalCenter: parent.verticalCenter
            size: ApStyle.px(20)
            lamp: done ? "done" : "lit"
            symbol: done || boxHover.hovered ? "check" : ""
            HoverHandler { id: boxHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { box.done = true; leave.start() } }
            Timer { id: leave; interval: 220; onTriggered: line.ticked() }
        }
        ApText {
            id: codeLabel
            visible: line.code !== ""
            x: line.check ? box.width + ApStyle.px(12) : 0
            anchors.verticalCenter: parent.verticalCenter
            kind: "code"
            font.weight: Font.Bold
            color: line.codeColor
            text: line.code
        }
        ApText {
            id: label
            x: (line.check ? box.width + ApStyle.px(12) : 0) + (codeLabel.visible ? Math.max(line.codeWidth, codeLabel.width) + ApStyle.px(14) : 0)
            width: Math.min(implicitWidth, parent.width - x - (endLabel.visible ? endLabel.width + ApStyle.px(14) : 0))
            anchors.verticalCenter: parent.verticalCenter
            font.weight: line.now ? Font.Bold : Font.Normal
            text: line.text
        }
        ApText {
            id: endLabel
            visible: line.end !== ""
            x: label.x + Math.max(line.textWidth, label.width) + ApStyle.px(14)
            anchors.baseline: label.baseline
            kind: "small"
            size: 17
            color: ApStyle.inkSoft
            text: line.end
        }
    }
    component Quiet: ApText {
        width: parent ? parent.width : 0
        height: root.rowHeight
        verticalAlignment: Text.AlignVCenter
        kind: "small"
        color: ApStyle.inkSoft
        wrapMode: Text.WordWrap
    }
    // The line to write a new to-do on
    component Write: Item {
        id: write
        property string hint
        signal accepted(string text)
        width: parent ? parent.width : 0
        height: ApStyle.px(44)
        TextInput {
            id: input
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            color: ApStyle.ink
            selectionColor: Qt.rgba(0, 0, 0, 0.18)
            selectedTextColor: ApStyle.ink
            font { family: ApStyle.sans; pixelSize: ApStyle.px(19) }
            clip: true
            onAccepted: { if (text.trim() !== "") { write.accepted(text.trim()); text = "" } }
        }
        ApText { visible: input.text === ""; anchors.verticalCenter: parent.verticalCenter; kind: "legal"; size: 19; color: ApStyle.inkFaint; text: write.hint }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: ApStyle.leader; color: ApStyle.ink; opacity: input.activeFocus ? 1 : 0.5 }
    }
    // The face of who speaks. Large (`live`), the figure itself and nothing around it: a core
    // in three dimensions, looking around (ApCore3D), else the portrait of this voice in this
    // mood (import.sh icons of ApertureAssets), else the icon of the design system. Small, the mark every one of the staff has, as GLaDOS's
    // pointer has it: a dark disc with a dark ring and the lamp of their eye in it
    component Face: Item {
        id: face
        property string channel: "glados"
        property real size: ApStyle.px(120)
        /// The core itself, alive: only for the one that is large
        property bool live: false
        /// The stage reads this one's line aloud now
        property bool said: false
        readonly property color tint: ApStyle.eye(channel)
        readonly property string mood: root.ap.moodOf(channel)
        readonly property url own: root.ap.iconOf(channel, mood)
        readonly property bool isCore: ["wheatley", "anxiety", "anger", "morality", "curiosity", "space", "adventure"].indexOf(channel) >= 0
        readonly property bool solid: figure.status === Loader.Ready && figure.item !== null && figure.item.ready
        width: size
        height: size
        Rectangle {
            visible: !face.live
            anchors.fill: parent
            radius: width / 2
            color: ApStyle.smokeTop
            border.width: ApStyle.px(1.5)
            border.color: "#3a3f46"
            Rectangle {
                anchors.centerIn: parent
                width: face.size * 0.55
                height: width
                radius: width / 2
                color: face.tint
            }
        }
        // It rings while its line is spoken
        Rectangle {
            id: wave
            property real grow: 0
            anchors.centerIn: parent
            width: face.size * (1 + grow * 0.3)
            height: width
            radius: width / 2
            color: "transparent"
            border.width: ApStyle.leader
            border.color: face.tint
            opacity: face.said ? (1 - grow) * 0.8 : 0
            NumberAnimation on grow { running: face.said && face.visible; loops: Animation.Infinite; from: 0; to: 1; duration: 1100; easing.type: Easing.OutCubic }
        }
        ClippingRectangle {
            visible: face.live && face.own.toString() !== "" && !face.solid
            anchors.centerIn: parent
            width: face.size * 0.88
            height: width
            radius: width / 2
            color: "transparent"
            Image { anchors.fill: parent; source: face.own; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(256, 256); mipmap: true }
        }
        Loader {
            id: figure
            asynchronous: true
            anchors.centerIn: parent
            width: face.size * 1.16
            height: width
            active: face.live && face.isCore && root.ap.coreModel !== "" && ApStage.wave >= 3
            visible: face.solid
            opacity: status === Loader.Ready ? 1 : 0
            scale: status === Loader.Ready ? 1 : 0.94
            Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
            // Qt Quick 3D may be missing: then the icon below stays
            source: active ? Qt.resolvedUrl("ApCore3D.qml") : ""
            onLoaded: { item.portrait = true; item.model = root.ap.coreModel }
        }
        Binding { target: figure.item; property: "tint"; value: face.tint; when: figure.status === Loader.Ready }
        Binding { target: figure.item; property: "speaking"; value: face.said; when: figure.status === Loader.Ready }
        Binding { target: figure.item; property: "who"; value: face.channel; when: figure.status === Loader.Ready }
        Core {
            visible: face.live && face.own.toString() === "" && !face.solid
            anchors.centerIn: parent
            persona: root.ap.personas[face.channel] || "glados"
            size: face.size * 0.66
            face: face.mood === "alert" ? "alarmed" : face.mood === "pleased" ? "pleased" : face.channel === "morality" ? "sceptical" : ""
            mode: face.said ? "speaking" : "idle"
        }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: body.y + body.height
        clip: root.detail
        interactive: root.detail && contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Loader {
            id: body
            y: root.ruleGap
            opacity: root.glow
            width: parent.width
            height: root.detail ? (item ? item.implicitHeight : 0) : root.height - root.ruleGap
            sourceComponent: root.kind === "todos" ? todos : root.kind === "today" ? today : root.kind === "system" ? system
                : root.kind === "facility" ? facility : root.kind === "staff" ? staff : board
        }
    }

    // ------------------------------------------------------------------ To-dos: the way out
    Component {
        id: todos
        Item {
            id: todo
            readonly property int open: root.ap.todos.length
            readonly property real dayStart: new Date(root.ap.now.getFullYear(), root.ap.now.getMonth(), root.ap.now.getDate()).getTime()
            function state(t) {
                if (!t.due) return ""
                const at = new Date(t.due).getTime()
                return at < dayStart ? "late" : at < dayStart + 86400000 ? "due" : ""
            }
            readonly property int late: root.ap.todos.filter(t => todo.state(t) === "late").length
            readonly property int due: root.ap.todos.filter(t => todo.state(t) === "due").length
            /// The rows there is room for: the corridor keeps what it needs
            /// The rows there is room for: the corridor keeps what it needs, unless that would
            /// leave fewer than three; then the corridor gives way to the list
            readonly property int withCorridor: Math.floor((height - head.height - ApStyle.px(10) - ApStyle.px(136)) / root.rowHeight)
            readonly property int room: root.detail ? open : Math.max(1, withCorridor >= Math.min(3, open) ? withCorridor : Math.floor((height - head.height - ApStyle.px(10)) / root.rowHeight))
            /// With more to-dos than rows the last row says how many more, if there are two
            /// rows at least; with one there is only the first to-do
            readonly property int shown: open > room ? (room >= 2 ? room - 1 : 1) : open
            implicitHeight: root.detail ? head.height + ApStyle.px(10) + Math.max(list.height, corridor.height) + ApStyle.px(10)
                : head.height + ApStyle.px(10) + list.height + ApStyle.px(16) + corridor.height + ApStyle.px(10)

            Sign {
                id: head
                figure: root.ap.signedIn ? root.figures(todo.open) : ""
                lead: !root.ap.signedIn ? "Signed out." : todo.open === 1 ? "To-do" : "To-dos"
                said: !root.ap.signedIn ? "Super A opens the sidebar for that."
                    : (todo.open === 1 ? "stands" : "stand") + " between you and the way out."
                        + (todo.late === 0 && todo.due > 0 ? " " + root.words(todo.due) + (todo.due === 1 ? " is" : " are") + " due today." : "")
                alarm: !root.ap.signedIn || todo.late === 0 ? ""
                    : root.words(todo.late) + (todo.late === 1 ? " is" : " are") + " overdue" + (todo.due > 0 ? ", " + root.lower(root.words(todo.due)) + " due today." : ".")
            }
            // In the detail the list takes the left five eighths and the corridor stands beside it
            Column {
                id: list
                y: head.height + ApStyle.px(10)
                width: root.detail ? parent.width * 5 / 8 : parent.width
                Repeater {
                    model: root.ap.todos.slice(0, todo.shown)
                    Item {
                        id: step
                        required property var modelData
                        required property int index
                        readonly property string state: todo.state(modelData)
                        width: list.width
                        height: root.rowHeight
                        // Its number on a tile of the sign, as on its box in the corridor: orange
                        // when it was due before today, lined in orange when it is due today;
                        // under the pointer it shows the tick it would get, and a press ticks it off
                        ApIcon {
                            id: station
                            property bool done: false
                            anchors.verticalCenter: parent.verticalCenter
                            size: ApStyle.px(26)
                            lamp: done ? "done" : step.state === "late" ? "alert" : "lit"
                            border.color: step.state === "due" && !done ? ApStyle.orange : ApStyle.hair
                            border.width: done || step.state === "late" ? 0 : step.state === "due" ? ApStyle.leader : ApStyle.line
                            symbol: done || stationHover.hovered ? "check" : ""
                            text: step.index + 1
                            HoverHandler { id: stationHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { station.done = true; leave.start() } }
                            Timer { id: leave; interval: 220; onTriggered: root.ap.tick(step.modelData) }
                        }
                        ApText {
                            id: what
                            x: station.width + ApStyle.px(12)
                            width: Math.min(implicitWidth, parent.width - x - (when.visible ? when.width + ApStyle.px(12) : 0))
                            anchors.verticalCenter: parent.verticalCenter
                            text: step.modelData.title
                        }
                        // When it is due, right after it: orange when that is today or was before
                        ApText {
                            id: when
                            visible: !!step.modelData.due
                            x: what.x + what.width + ApStyle.px(12)
                            anchors.baseline: what.baseline
                            kind: "title"
                            size: 17
                            color: step.state !== "" ? ApStyle.orangeText : ApStyle.inkSoft
                            text: !step.modelData.due ? "" : step.state === "due" ? "today" : Qt.formatDateTime(new Date(step.modelData.due), "d MMM")
                        }
                    }
                }
                Quiet {
                    visible: todo.open > todo.shown && todo.room >= 2
                    x: ApStyle.px(39)
                    text: "and " + root.lower(root.words(todo.open - todo.shown)) + " more"
                }
                Write {
                    visible: root.detail && root.ap.signedIn
                    hint: "A new to-do"
                    onAccepted: text => root.ap.addTodo(text)
                }
            }
            // What is left of the note: the corridor (ApProp3D) with a box for every to-do,
            // the door at its end, and someone on the way there
            Loader {
                id: corridor
                asynchronous: true
                readonly property real room: root.detail ? ApStyle.px(250) : todo.height - list.y - list.height - ApStyle.px(6)
                readonly property bool fits: room >= ApStyle.px(96)
                active: fits && ApStage.wave >= 4
                visible: fits
                opacity: status === Loader.Ready ? 1 : 0
                scale: status === Loader.Ready ? 1 : 0.94
                Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                x: root.detail ? todo.width * 5 / 8 + ApStyle.px(24) : 0
                y: root.detail ? list.y : todo.height - height
                height: fits ? (root.detail ? width * 168 / 446 : Math.min(room, ApStyle.px(196), todo.width * 168 / 446)) : 0
                width: root.detail ? todo.width * 3 / 8 - ApStyle.px(24) : Math.min(todo.width, height * 446 / 168)
                // Qt Quick 3D may be missing: then the list stands alone
                source: active ? Qt.resolvedUrl("ApProp3D.qml") : ""
                onLoaded: item.kind = "door"
            }
            ApGhost { x: corridor.x; y: corridor.y; width: corridor.width; height: corridor.height; waiting: corridor.fits && corridor.status !== Loader.Ready }
            Binding { target: corridor.item; property: "open"; value: todo.open; when: corridor.status === Loader.Ready }
            Binding { target: corridor.item; property: "manned"; value: root.ap.signedIn; when: corridor.status === Loader.Ready }
            Binding { target: corridor.item; property: "live"; value: root.ap.open; when: corridor.status === Loader.Ready }
        }
    }

    // ------------------------------------------------------------------ Today: the day as a rail
    Component {
        id: today
        Item {
            id: day
            readonly property var timed: root.ap.today.filter(e => !e.all_day && e.starts_at)
            readonly property var whole: root.ap.today.filter(e => e.all_day)
            function hours(d) { return d.getHours() + d.getMinutes() / 60 }
            function endOf(e) { return e.ends_at ? hours(new Date(e.ends_at)) : hours(new Date(e.starts_at)) + 0.5 }
            readonly property real nowAt: hours(root.ap.now)
            readonly property var running: timed.find(e => new Date(e.starts_at) <= root.ap.now && e.ends_at && new Date(e.ends_at) > root.ap.now) || null
            readonly property var coming: timed.filter(e => new Date(e.starts_at) > root.ap.now)
            /// The hours the rail shows: the day from eight to ten, wider where something lies outside
            readonly property real from: Math.max(0, Math.floor(Math.min(8, nowAt - 1, ...timed.map(e => hours(new Date(e.starts_at))))))
            readonly property real to: Math.min(24, Math.ceil(Math.max(22, nowAt + 1, ...timed.map(e => endOf(e)))))
            function at(e) { return e.title + " at " + root.clock(e.starts_at) }
            implicitHeight: rail.y + rail.height + ApStyle.px(34) + week.height + ApStyle.px(10)

            // The time in the tall figures of a chamber number, the day beside it
            ApText { id: time; y: -ApStyle.px(13); kind: "numeral"; elide: Text.ElideNone; text: Qt.formatDateTime(root.ap.now, "HH:mm") }
            Column {
                x: time.width + ApStyle.px(14)
                anchors.bottom: time.baseline
                anchors.bottomMargin: -ApStyle.px(2)
                ApText { kind: "title"; text: Qt.formatDateTime(root.ap.now, "dddd") }
                ApText { kind: "small"; color: ApStyle.inkSoft; text: Qt.formatDateTime(root.ap.now, "d MMMM yyyy") }
            }
            Head {
                id: head
                y: time.y + time.height - ApStyle.px(10)
                lead: !root.ap.signedIn ? "No calendar" : day.running ? day.running.title : day.coming.length > 0 ? day.coming[0].title
                    : root.ap.today.length > 0 ? "Nothing more" : "Nothing"
                said: {
                    if (!root.ap.signedIn) return "while signed out."
                    let s
                    const next = day.coming
                    if (day.running)
                        s = "until " + root.clock(day.running.ends_at) + "." + (next.length > 0 ? " Then " + day.at(next[0]) + (next.length > 1 ? " and " + day.at(next[1]) : "") + "." : "")
                    else if (next.length > 0)
                        s = "at " + root.clock(next[0].starts_at) + (next.length > 1 ? ", then " + day.at(next[1]) : "") + "."
                    else s = "is scheduled today."
                    if (day.whole.length > 0) s += " All day: " + day.whole.map(e => e.title).join(", ") + "."
                    return s
                }
            }
            // The day (ApProp3D): a block for every appointment, and someone standing at now
            Loader {
                id: rail
                asynchronous: true
                // In the detail it runs across the whole width
                readonly property real room: root.detail ? day.width * 150 / 446 : day.height - head.y - head.height - ApStyle.px(10) - ApStyle.px(24)
                readonly property bool fits: room >= ApStyle.px(70)
                active: fits && ApStage.wave >= 4
                visible: fits
                opacity: status === Loader.Ready ? 1 : 0
                scale: status === Loader.Ready ? 1 : 0.94
                Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                y: head.y + head.height + ApStyle.px(10)
                width: root.detail ? day.width : Math.min(day.width, ApStyle.px(700))
                height: fits ? Math.min(room, width * 150 / 446) : 0
                source: active ? Qt.resolvedUrl("ApProp3D.qml") : ""
                onLoaded: item.kind = "rail"
            }
            ApGhost { x: rail.x; y: rail.y; width: rail.width; height: rail.height; waiting: rail.fits && rail.status !== Loader.Ready }
            Binding { target: rail.item; property: "dayFrom"; value: day.from; when: rail.status === Loader.Ready }
            Binding { target: rail.item; property: "dayTo"; value: day.to; when: rail.status === Loader.Ready }
            Binding { target: rail.item; property: "hour"; value: day.nowAt; when: rail.status === Loader.Ready }
            Binding { target: rail.item; property: "manned"; value: root.ap.signedIn; when: rail.status === Loader.Ready }
            Binding { target: rail.item; property: "live"; value: root.ap.open; when: rail.status === Loader.Ready }
            Binding {
                target: rail.item
                property: "blocks"
                value: day.timed.map(e => ({ from: day.hours(new Date(e.starts_at)), to: day.endOf(e) }))
                when: rail.status === Loader.Ready
            }
            // The hours under it
            Repeater {
                model: rail.status === Loader.Ready ? Math.floor((day.to - Math.ceil(day.from / 3) * 3) / 3) + 1 : 0
                ApText {
                    required property int index
                    readonly property real hour: Math.ceil(day.from / 3) * 3 + index * 3
                    readonly property point at: rail.item ? rail.item.hourAt(hour) : Qt.point(0, 0)
                    x: rail.x + at.x - width / 2
                    y: rail.y + at.y + ApStyle.px(3)
                    kind: "small"
                    elide: Text.ElideNone
                    color: ApStyle.inkSoft
                    text: ApStyle.two(hour)
                }
            }
            // What runs and what comes, named over its block, with a leader down to it
            Repeater {
                model: rail.status === Loader.Ready ? day.timed.filter(e => day.endOf(e) > day.nowAt).slice(0, 4) : []
                Item {
                    id: named
                    required property var modelData
                    required property int index
                    readonly property point peak: rail.item ? rail.item.blockTop({ from: day.hours(new Date(modelData.starts_at)), to: day.endOf(modelData) }) : Qt.point(0, 0)
                    readonly property real lift: ApStyle.px(index % 2 === 0 ? 34 : 58)
                    x: rail.x + peak.x
                    y: rail.y + peak.y
                    Rectangle { x: -width / 2; y: -named.lift + ApStyle.px(2); width: ApStyle.leader; height: named.lift - ApStyle.px(2); color: ApStyle.ink }
                    Rectangle { x: -width / 2; y: -height / 2; width: ApStyle.dot; height: width; radius: width / 2; color: ApStyle.ink }
                    ApText {
                        x: Math.max(-named.x, Math.min(day.width - named.x - width, -width / 2))
                        y: -named.lift - height + ApStyle.px(2)
                        width: Math.min(implicitWidth, ApStyle.px(190))
                        kind: "title"
                        size: 17
                        text: named.modelData.title
                    }
                }
            }
            // In the detail: the next seven days
            Column {
                id: week
                visible: root.detail
                y: rail.y + rail.height + ApStyle.px(34)
                width: parent.width
                height: visible ? implicitHeight : 0
                Repeater {
                    model: root.detail ? root.ap.week : []
                    Line {
                        required property var modelData
                        code: Qt.formatDateTime(new Date(modelData.starts_at || modelData.due), modelData.all_day ? "ddd d MMM" : "ddd HH:mm")
                        codeWidth: ApStyle.px(96)
                        text: modelData.title
                        end: modelData.ends_at && !modelData.all_day ? "until " + root.clock(modelData.ends_at) : ""
                        now: !modelData.all_day && !!modelData.starts_at && new Date(modelData.starts_at) <= root.ap.now
                            && (!modelData.ends_at || new Date(modelData.ends_at) > root.ap.now)
                    }
                }
                Quiet {
                    visible: root.ap.week.length === 0
                    text: root.ap.signedIn ? "Nothing in the next seven days" : "Signed out"
                }
            }
        }
    }

    // ------------------------------------------------------------------ This machine, lifted apart
    Component {
        id: system
        Item {
            id: stack
            readonly property var parts: [
                { name: "Processor", value: root.ap.cpu || 0, note: "" },
                { name: "Memory", value: root.ap.memShare || 0, note: (root.ap.memUsed / 1073741824).toFixed(1) + " GiB" },
                { name: "Disk", value: root.ap.disk || 0, note: "" }
            ]
            readonly property bool solid: picture.status === Loader.Ready
            readonly property string worst: parts[2].value >= 0.85 ? "is low on disk." : parts[1].value >= 0.85 ? "is low on memory."
                : parts[0].value >= 0.85 ? "is working hard." : ""
            implicitHeight: head.height + ApStyle.px(root.detail ? 312 : 330)
            function gib(bytes) { const g = bytes / 1073741824; return g >= 100 ? Math.round(g) : g.toFixed(1) }
            /// "3 days and 4 hours", "5 hours and 12 minutes", "40 minutes"
            function span(seconds) {
                const d = Math.floor(seconds / 86400), h = Math.floor(seconds % 86400 / 3600), m = Math.floor(seconds % 3600 / 60)
                const some = (n, one) => n + " " + one + (n === 1 ? "" : "s")
                return d > 0 ? some(d, "day") + " and " + some(h, "hour") : h > 0 ? some(h, "hour") + " and " + some(m, "minute") : some(m, "minute")
            }
            /// The leader to its box in the building begins where the picture stands
            readonly property point anchor: solid ? Qt.point(picture.x + picture.item.foot.x, picture.y + picture.item.foot.y) : Qt.point(-1, -1)

            Head {
                id: head
                lead: "This machine"
                said: stack.worst === "" ? "is at ease." : ""
                alarm: stack.worst
            }
            // Its three parts in three dimensions (ApProp3D), on the right
            Loader {
                id: picture
                asynchronous: true
                y: head.height + ApStyle.px(4)
                height: Math.max(ApStyle.px(60), (root.detail ? ApStyle.px(320) : stack.height - y))
                width: Math.min(stack.width * 0.56, height * 215 / 312)
                x: stack.width - width
                // Qt Quick 3D may be missing: then the three figures stand alone
                active: ApStage.wave >= 4
                source: active ? Qt.resolvedUrl("ApProp3D.qml") : ""
                opacity: status === Loader.Ready ? 1 : 0
                scale: status === Loader.Ready ? 1 : 0.94
                Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                onLoaded: item.kind = "machine"
            }
            ApGhost { x: picture.x; y: picture.y; width: picture.width; height: picture.height; waiting: picture.status !== Loader.Ready }
            Binding { target: picture.item; property: "shares"; value: stack.parts.map(p => p.value); when: stack.solid }
            Binding { target: picture.item; property: "live"; value: root.ap.open; when: stack.solid }
            // The detail: what stands behind the three figures, as a list beside the picture
            Column {
                visible: root.detail
                y: picture.y + ApStyle.px(28)
                width: stack.width * 0.42
                Line {
                    visible: root.ap.cores > 0
                    code: "Processor"; codeWidth: ApStyle.px(104)
                    text: root.ap.cores + " cores, load " + root.ap.loadAverage.toFixed(2)
                }
                Line {
                    visible: root.ap.memTotal > 0
                    code: "Memory"; codeWidth: ApStyle.px(104)
                    text: stack.gib(root.ap.memUsed) + " of " + stack.gib(root.ap.memTotal) + " GiB"
                }
                Line {
                    visible: root.ap.swapTotal > 0
                    code: "Swap"; codeWidth: ApStyle.px(104)
                    text: stack.gib(root.ap.swapUsed) + " of " + stack.gib(root.ap.swapTotal) + " GiB"
                }
                Line {
                    visible: root.ap.diskTotal > 0
                    code: "Disk"; codeWidth: ApStyle.px(104)
                    codeColor: stack.parts[2].value >= 0.85 ? ApStyle.orangeText : ApStyle.inkSoft
                    text: stack.gib(root.ap.diskUsed) + " of " + stack.gib(root.ap.diskTotal) + " GiB, " + stack.gib(Math.max(0, root.ap.diskTotal - root.ap.diskUsed)) + " free"
                }
                Line {
                    visible: root.ap.upSeconds > 0
                    code: "Running"; codeWidth: ApStyle.px(104)
                    text: "for " + stack.span(root.ap.upSeconds)
                }
                Line {
                    visible: root.ap.kernel !== ""
                    code: "Kernel"; codeWidth: ApStyle.px(104)
                    text: "Linux " + root.ap.kernel
                }
            }
            // What each part is and how full it is, in columns, with a leader to it
            ApText { id: longest; visible: false; kind: "title"; elide: Text.ElideNone; text: "Processor" }
            Repeater {
                model: 3
                Item {
                    id: part
                    required property int index
                    readonly property var what: stack.parts[index]
                    readonly property bool high: what.value >= 0.85
                    readonly property color tone: high ? ApStyle.orange : ApStyle.ink
                    /// Where its part lies in the picture; without one the three stand in a column
                    readonly property point to: stack.solid ? Qt.point(picture.x + picture.item.corner(index, -1).x, picture.y + picture.item.corner(index, -1).y)
                        : Qt.point(stack.width, picture.y + picture.height * (0.2 + index * 0.3))
                    readonly property real nameX: to.x - ApStyle.px(46) - longest.implicitWidth
                    Rectangle { x: name.x + name.width + ApStyle.px(10); y: part.to.y - height / 2; width: part.to.x - x; height: ApStyle.leader; color: part.tone }
                    Rectangle { visible: stack.solid; x: part.to.x - width / 2; y: part.to.y - height / 2; width: ApStyle.dot; height: width; radius: width / 2; color: part.tone }
                    ApText {
                        id: name
                        x: part.nameX
                        anchors.baseline: share.baseline
                        kind: "title"
                        elide: Text.ElideNone
                        text: part.what.name
                    }
                    ApText { id: unit; x: part.nameX - width - ApStyle.px(10); anchors.baseline: share.baseline; kind: "title"; elide: Text.ElideNone; color: part.high ? ApStyle.orangeText : ApStyle.ink; text: "%" }
                    // How full it is in the tall figures of a chamber number
                    ApText {
                        id: share
                        x: unit.x - width - ApStyle.px(4)
                        y: part.to.y - height * 0.56
                        kind: "numeral"
                        size: 46
                        elide: Text.ElideNone
                        color: part.high ? ApStyle.orangeText : ApStyle.ink
                        text: Math.round(part.what.value * 100)
                    }
                    ApText {
                        visible: part.what.note !== ""
                        x: part.nameX
                        y: part.to.y + ApStyle.px(13)
                        kind: "small"
                        elide: Text.ElideNone
                        color: ApStyle.inkSoft
                        text: part.what.note
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ The facility
    Component {
        id: facility
        Item {
            id: plant
            function short(a) { return ((a.data && a.data.name) || a.title || "").replace(/^DEG-/, "") }
            function state(a) {
                if (a.status === "planned") return "planned"
                if (!a.monitoring) return "blind"
                return a.monitoring.status === "up" ? "up" : a.monitoring.status === "down" ? "down" : "blind"
            }
            readonly property int networks: {
                const seen = {}
                for (const a of root.ap.assets) seen[(a.data && a.data.vlan) || "other"] = true
                return Object.keys(seen).length
            }
            readonly property int up: root.ap.assets.filter(a => plant.state(a) === "up").length
            readonly property var down: root.ap.assets.filter(a => plant.state(a) === "down")
            readonly property int rows: root.detail ? root.ap.incidents.length : Math.max(0, Math.min(root.ap.incidents.length, Math.floor((height - head.height - ApStyle.px(8)) / root.rowHeight)))
            /// The machines room by room, in the order the building has them (ApScene)
            readonly property var wards: {
                const order = [], by = {}
                for (const a of root.ap.assets) {
                    const net = (a.data && a.data.vlan) || "other"
                    if (!by[net]) { by[net] = []; order.push(net) }
                    by[net].push(a)
                }
                return order.map(n => ({ name: n, machines: by[n] }))
            }
            /// Two columns of about the same height; a room is not split
            readonly property var sides: {
                const high = w => w.machines.length + 1.5
                const all = wards.reduce((sum, w) => sum + high(w), 0)
                const left = [], right = []
                let sum = 0
                for (const w of wards) {
                    if (right.length === 0 && sum + high(w) / 2 <= all / 2) { left.push(w); sum += high(w) }
                    else right.push(w)
                }
                return right.length > 0 ? [left, right] : [left]
            }
            readonly property real gutter: ApStyle.px(56)
            /// The room of one reading in a row
            readonly property real reading: ApStyle.px(74)
            implicitHeight: head.height + ApStyle.px(12) + lists.height + ApStyle.px(20)
            /// The leader to the building begins under its words
            readonly property point anchor: root.ap.assets.length > 0 ? Qt.point(ApStyle.px(2), head.height + ApStyle.px(7)) : Qt.point(-1, -1)

            Sign {
                id: sign
                figure: root.ap.assets.length > 0 ? root.figures(root.ap.assets.length) : ""
                lead: root.ap.assets.length === 0 ? (root.ap.signedIn ? "No machine" : "Signed out.")
                    : root.ap.assets.length === 1 ? "Machine" : "Machines"
                said: root.ap.assets.length === 0 ? (root.ap.signedIn ? "is known yet." : "The house is dark.")
                    : "in " + root.lower(root.words(plant.networks)) + (plant.networks === 1 ? " network. " : " networks. ")
                        + (plant.up === root.ap.assets.length ? "All run." : plant.up + " run.")
                alarm: plant.down.length === 0 ? ""
                    : plant.down.length <= 2 ? plant.down.map(a => (a.data && a.data.name) || a.title).join(" and ") + (plant.down.length === 1 ? " is down." : " are down.")
                    : root.words(plant.down.length) + " are down."
            }
            // Its networks as the row of pictograms of a chamber sign, in the order the building
            // has its rooms: on a pale tile where any of it runs, orange where a machine is down,
            // faint where nothing of it is watched. A network the design system has no
            // pictogram for shows its initial.
            Row {
                id: nets
                // Only where the note has room for it under its sign
                visible: root.ap.assets.length > 0 && (root.detail || sign.height + ApStyle.px(10 + 26) <= plant.height)
                y: sign.height + ApStyle.px(10)
                spacing: ApStyle.px(5)
                Repeater {
                    model: plant.wards
                    ApIcon {
                        required property var modelData
                        readonly property var at: modelData.machines.map(a => plant.state(a))
                        size: ApStyle.px(26)
                        pictogram: Pictograms.path(modelData.name) !== "" ? modelData.name : ""
                        text: pictogram === "" ? modelData.name.charAt(0).toUpperCase() : ""
                        lamp: at.indexOf("down") >= 0 ? "alert" : at.indexOf("up") >= 0 ? "lit" : "off"
                    }
                }
            }
            /// The head: the sign and its row of networks
            Item {
                id: head
                width: parent.width
                height: nets.visible ? nets.y + nets.height : sign.height
            }
            Column {
                id: lists
                y: head.height + ApStyle.px(12)
                width: parent.width
                // The incidents that are open
                Repeater {
                    model: root.ap.incidents.slice(0, plant.rows)
                    Line {
                        required property var modelData
                        code: modelData.key
                        codeColor: ApStyle.orangeText
                        text: modelData.title
                        end: modelData.created_at ? "since " + Qt.formatDateTime(new Date(modelData.created_at), "d MMM HH:mm") : ""
                    }
                }
                Item { visible: root.detail && root.ap.incidents.length > 0; width: 1; height: ApStyle.px(14) }
                // In the detail: every machine, room by room as the building shows them, in two
                // columns. What each is at stands under the three heads; what is high is orange
                Row {
                    visible: root.detail
                    spacing: plant.gutter
                    Repeater {
                        model: root.detail ? plant.sides : []
                        Column {
                            id: side
                            required property var modelData
                            width: (lists.width - plant.gutter) / 2
                            Repeater {
                                model: side.modelData
                                Column {
                                    id: ward
                                    required property var modelData
                                    required property int index
                                    width: side.width
                                    topPadding: index > 0 ? ApStyle.px(14) : 0
                                    Item {
                                        width: parent.width
                                        height: ApStyle.px(34)
                                        // The room's pictogram, as in the row under the sign
                                        ApIcon {
                                            id: wardMark
                                            readonly property var at: ward.modelData.machines.map(a => plant.state(a))
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: ApStyle.px(24)
                                            pictogram: Pictograms.path(ward.modelData.name) !== "" ? ward.modelData.name : ""
                                            text: pictogram === "" ? ward.modelData.name.charAt(0).toUpperCase() : ""
                                            lamp: at.indexOf("down") >= 0 ? "alert" : at.indexOf("up") >= 0 ? "lit" : "off"
                                        }
                                        ApText { id: wardName; x: wardMark.width + ApStyle.px(10); anchors.verticalCenter: parent.verticalCenter; kind: "title"; text: ward.modelData.name }
                                        Repeater {
                                            model: ward.index === 0 ? ["processor", "memory", "disk"] : []
                                            ApText {
                                                required property string modelData
                                                required property int index
                                                x: side.width - (3 - index) * plant.reading
                                                width: plant.reading
                                                anchors.baseline: wardName.baseline
                                                horizontalAlignment: Text.AlignRight
                                                elide: Text.ElideNone
                                                kind: "legal"
                                                color: ApStyle.inkSoft
                                                text: modelData
                                            }
                                        }
                                    }
                                    Repeater {
                                        model: ward.modelData.machines
                                        Item {
                                            id: entry
                                            required property var modelData
                                            readonly property var m: modelData.monitoring
                                            readonly property string at: plant.state(modelData)
                                            width: side.width
                                            height: ApStyle.px(32)
                                            ApText {
                                                id: entryName
                                                anchors.verticalCenter: parent.verticalCenter
                                                kind: "code"
                                                size: 17
                                                font.weight: Font.Bold
                                                color: entry.at === "down" ? ApStyle.orangeText : ApStyle.ink
                                                text: plant.short(entry.modelData)
                                            }
                                            ApText {
                                                x: ApStyle.px(98)
                                                anchors.baseline: entryName.baseline
                                                kind: "small"
                                                color: ApStyle.inkSoft
                                                text: (entry.modelData.data && entry.modelData.data.address) || ""
                                            }
                                            Repeater {
                                                model: entry.at === "up" ? [entry.m.cpu, entry.m.memory, entry.m.disk] : []
                                                ApText {
                                                    required property var modelData
                                                    required property int index
                                                    readonly property bool known: modelData !== null && modelData !== undefined
                                                    readonly property bool high: known && modelData >= 85
                                                    x: side.width - (3 - index) * plant.reading
                                                    width: plant.reading
                                                    anchors.baseline: entryName.baseline
                                                    horizontalAlignment: Text.AlignRight
                                                    elide: Text.ElideNone
                                                    size: 17
                                                    font.weight: high ? Font.Bold : Font.Normal
                                                    color: high ? ApStyle.orangeText : ApStyle.ink
                                                    text: known ? Math.round(modelData) + " %" : "–"
                                                }
                                            }
                                            // No readings: the word for why
                                            ApText {
                                                visible: entry.at !== "up"
                                                anchors.right: parent.right
                                                anchors.baseline: entryName.baseline
                                                kind: "small"
                                                font.weight: entry.at === "down" ? Font.Bold : Font.Normal
                                                color: entry.at === "down" ? ApStyle.orangeText : ApStyle.inkSoft
                                                text: entry.at === "down" || entry.at === "planned" ? entry.at : entry.m ? entry.m.status : "not watched"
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
    }

    // ------------------------------------------------------------------ The staff
    // Who wrote last, with their face in a ring of the colour of their eye and what they wrote
    // as a note; the ones before below it, small. While the stage reads a line aloud, its
    // face speaks. In the detail every message, with the key that takes it off the list.
    Component {
        id: staff
        Item {
            id: crew
            readonly property var all: root.ap.staff.slice().sort((a, b) => (b.created_at || "").localeCompare(a.created_at || ""))
            readonly property var first: all.length > 0 ? all[0] : null
            function channelOf(m) { return (m && m.channel) || "glados" }
            function saidNow(m) {
                return !!m && ApStage.speaking && ApStage.caption !== null && ApStage.caption.who === channelOf(m) && ApStage.caption.text === (m.text || "")
            }
            readonly property real ring: Math.min(ApStyle.px(128), Math.max(ApStyle.px(72), height * 0.56))
            readonly property int room: Math.max(0, Math.floor((height - top.height - ApStyle.px(10)) / ApStyle.px(40)))
            implicitHeight: every.height + ApStyle.px(20)

            // On the slide: the newest, large
            Item {
                id: top
                visible: !root.detail
                width: parent.width
                height: visible ? Math.max(crew.ring, words.height + stamp.height) : 0
                Face {
                    id: who
                    size: crew.ring
                    live: true
                    channel: crew.channelOf(crew.first)
                    said: crew.saidNow(crew.first)
                    visible: crew.first !== null
                }
                Head {
                    id: words
                    x: crew.first ? crew.ring + ApStyle.px(18) : 0
                    width: parent.width - x
                    height: Math.min(implicitHeight, crew.height - stamp.height)
                    clip: true
                    leadSize: crew.first ? 30 : 36
                    lead: crew.first ? (root.ap.names[who.channel] || who.channel) : root.ap.signedIn ? "The staff" : "Signed out."
                    said: crew.first ? (crew.first.text || "") : root.ap.signedIn ? "is quiet." : "Nobody reports."
                    tone: crew.first && root.ap.moodOf(who.channel) === "alert" ? ApStyle.orangeText : ApStyle.ink
                }
                ApText {
                    id: stamp
                    visible: !!crew.first && !!crew.first.created_at
                    x: words.x
                    y: words.height + ApStyle.px(2)
                    kind: "small"
                    color: ApStyle.inkSoft
                    text: crew.first && crew.first.created_at ? "at " + Qt.formatDateTime(new Date(crew.first.created_at), "HH:mm")
                        + (crew.all.length > 1 ? ", and " + root.lower(root.words(crew.all.length - 1)) + " before" : "") : ""
                }
            }
            // The ones before it
            Column {
                visible: !root.detail
                y: top.height + ApStyle.px(10)
                width: parent.width
                Repeater {
                    model: root.detail ? [] : crew.all.slice(1, 1 + crew.room)
                    Item {
                        id: earlier
                        required property var modelData
                        width: crew.width
                        height: ApStyle.px(40)
                        Face { id: small; y: (parent.height - height) / 2; size: ApStyle.px(22); channel: crew.channelOf(earlier.modelData); said: crew.saidNow(earlier.modelData) }
                        ApText { id: by; x: small.width + ApStyle.px(12); anchors.verticalCenter: parent.verticalCenter; kind: "title"; size: 19; text: root.ap.names[small.channel] || small.channel }
                        ApText {
                            x: by.x + by.width + ApStyle.px(10)
                            width: parent.width - x
                            anchors.baseline: by.baseline
                            kind: "small"
                            size: 17
                            text: earlier.modelData.text || ""
                        }
                    }
                }
            }
            // In the detail: every message
            Column {
                id: every
                visible: root.detail
                // Its keys stand in a column beside the key that closes the detail
                width: parent.width - root.headRoom
                height: visible ? implicitHeight : 0
                spacing: ApStyle.px(18)
                Repeater {
                    model: root.detail ? crew.all : []
                    Item {
                        id: message
                        required property var modelData
                        width: every.width
                        height: Math.max(portrait.height, told.height + ApStyle.px(24))
                        Face { id: portrait; size: ApStyle.px(36); channel: crew.channelOf(message.modelData); said: crew.saidNow(message.modelData) }
                        ApNote {
                            id: told
                            x: portrait.width + ApStyle.px(18)
                            width: parent.width - x - ack.width - ApStyle.px(18)
                            leadSize: 26
                            lead: root.ap.names[portrait.channel] || portrait.channel
                            said: message.modelData.text || ""
                        }
                        ApText {
                            x: told.x
                            y: told.height + ApStyle.px(2)
                            kind: "small"
                            color: ApStyle.inkSoft
                            text: message.modelData.created_at ? Qt.formatDateTime(new Date(message.modelData.created_at), "d MMM HH:mm") : ""
                        }
                        ApButton { id: ack; anchors.right: parent.right; y: ApStyle.px(8); symbol: "check"; text: "Read"; onClicked: root.ap.ack(message.modelData) }
                    }
                }
                Quiet { visible: crew.all.length === 0; text: root.ap.signedIn ? "The staff is quiet" : "Signed out" }
            }
        }
    }

    // ------------------------------------------------------------------ A plate of GLaDOS
    Component {
        id: board
        Item {
            id: plate
            readonly property var what: root.tile.plate
            readonly property bool written: !!what && (what.kind === "text" || what.kind === "item")
            readonly property int fits: root.detail ? 400 : Math.max(1, Math.floor((height - head.height - ApStyle.px(8)) / root.rowHeight))
            implicitHeight: head.height + ApStyle.px(8) + rows.height + ApStyle.px(20)
            Head {
                id: head
                lead: root.tile.title || "A plate"
                said: !plate.written ? "" : plate.what.kind === "text" ? plate.what.arg
                    : (root.plateRows.length > 0 ? (root.plateRows[0].body || root.plateRows[0].text) : "")
                height: root.detail ? implicitHeight : Math.min(implicitHeight, plate.height)
                clip: !root.detail
            }
            Column {
                id: rows
                y: head.height + ApStyle.px(8)
                width: parent.width
                Repeater {
                    model: !plate.what || plate.written ? [] : root.plateRows.slice(0, plate.fits)
                    Line {
                        required property var modelData
                        check: !!modelData.key && plate.what.kind === "list"
                        code: modelData.code || ""
                        text: modelData.text
                        end: modelData.end || ""
                        onTicked: { root.ap.tick(modelData); root.plateRows = root.plateRows.filter(r => r.key !== modelData.key) }
                    }
                }
                Quiet {
                    visible: !!plate.what && !plate.written && root.plateRows.length === 0
                    text: "Nothing here"
                }
            }
        }
    }
}
