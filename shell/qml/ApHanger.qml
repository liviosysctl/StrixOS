// Who speaks besides GLaDOS hangs over the building on Aperture's slide (ApSheet): the
// loudspeaker of the house, or the model Livio put there (ApCore3D). Every voice is a figure of
// its own: one is pulled up before the next is let down, and the hydraulics are heard when one
// moves. It hangs there for a line of the stage, stays while the stage plays, and hangs there for
// an alert that is open: what is wrong is written beside it, once on the whole slide, with a leader
// from under the words down to the machine. A tap sends an alert up; the next comes.
import QtQuick

Item {
    id: hanger

    required property var sheet
    /// Where the pointer is on the slide, and whether it is there: a core looks to it
    property point pointerAt
    property bool pointerThere: false
    /// The sheet is coming down with all who hang in it: its own sound is enough
    property bool arriving: false
    /// A detail lies over the slide: only who speaks hangs there then
    property bool away: false

    readonly property var spoken: ApStage.caption && ApStage.caption.who !== "glados" ? ApStage.caption : null
    property int seen: 0
    readonly property var alert: hanger.sheet.ap.alerts.length > 0 ? hanger.sheet.ap.alerts[seen % hanger.sheet.ap.alerts.length] : null
    /// It comes when the sheet stands, with the first of the figures (ApStage.wave), so its model
    /// does not hold up the sheet on its way down
    readonly property bool may: hanger.sheet.ap.open && hanger.sheet.arrived && ApStage.wave >= 1
    /// Who should hang there
    readonly property string want: !hanger.sheet.ap.open || (!may && kept === "") ? "" : spoken ? spoken.who : ApStage.playing && kept !== "" ? kept : alert && !away ? alert.who : ""
    /// Who hangs there: its eye has the colour of that voice
    property string kept: ""
    property real down: 0
    /// Its note, for whoever checks where it stands
    readonly property alias note: tag
    readonly property color tint: ApStyle.eye(kept === "" ? "glados" : kept)
    // A moment later: by then the sheet has said that it comes, and a gong has been heard
    onWantChanged: { turn.interval = ApStage.patience(); turn.restart() }
    Timer { id: turn; onTriggered: hanger.change() }
    function change() {
        if (want === kept) {
            // It was on its way up and is wanted after all
            if (hoist.running) { hoist.stop(); letDown.from = down; letDown.start() }
            return
        }
        letDown.stop()
        if (down <= 0.01) arrive()
        else if (!hoist.running) {
            // Heard only when it leaves for good: where the next comes down right after it,
            // the two sounds would lie on each other
            if (hanger.sheet.ap.open && want === "") ApStage.sound("raise")
            hoist.from = down
            hoist.start()
        }
    }
    function arrive() {
        kept = want
        if (want === "") return
        if (!hanger.arriving) ApStage.sound("lower")
        letDown.from = 0
        letDown.start()
    }
    NumberAnimation { id: hoist; target: hanger; property: "down"; to: 0; duration: ApStyle.ms(hanger.away ? 400 : 600); easing.type: Easing.InCubic; onFinished: hanger.arrive() }
    NumberAnimation { id: letDown; target: hanger; property: "down"; to: 1; duration: ApStyle.ms(900); easing.type: Easing.BezierSpline; easing.bezierCurve: ApStyle.lowering }
    visible: hanger.sheet.ap.open && down > 0.01
    // Its region of the grid, from the ceiling down: its note stands in the first of its columns,
    // on the line of the other notes of that row, and the figure hangs over the last
    readonly property var home: hanger.sheet.region("hanger")
    readonly property var column: hanger.sheet.cells(hanger.sheet.regions.hanger.x + hanger.sheet.regions.hanger.w - 1, 0, 1, 1)
    readonly property var noted: hanger.sheet.cells(hanger.sheet.regions.hanger.x, 0, hanger.sheet.regions.hanger.w - 1, 1)
    /// The machine its note is about while it stands there, or nothing, and the rule under the
    /// note, from which the leader to that machine goes (in this item's coordinates)
    readonly property string machine: tag.on ? hanger.alert.machine : ""
    readonly property rect rule: Qt.rect(tag.x, tag.y + tag.height + ApStyle.px(5), tag.width, 0)
    x: home.x
    y: 0
    z: 25
    width: home.width
    height: home.y + home.height
    Loader {
        id: figure
        // Large enough to read its face, in the middle of its column: the core itself is
        // about as wide as the column, and the rod it hangs on runs out of the top
        x: hanger.column.x + hanger.column.width / 2 - width / 2 - hanger.x
        width: ApStyle.px(330)
        height: ApStyle.px(384)
        /// The turrets do not hang on an arm: the claw brings one of them down
        readonly property bool carried: hanger.kept === "turrets" && hanger.sheet.clawModel !== "" && hanger.sheet.turretModel !== ""
        source: Qt.resolvedUrl(carried ? "ApClaw3D.qml" : hanger.sheet.coreModel !== "" ? "ApCore3D.qml" : "ApUnit3D.qml")
        onLoaded: {
            if (carried) { item.model = hanger.sheet.clawModel; item.turret = hanger.sheet.turretModel }
            else if (hanger.sheet.coreModel !== "") item.model = hanger.sheet.coreModel
        }
        Binding { target: figure.item; property: "tint"; value: hanger.tint; when: figure.status === Loader.Ready }
        Binding { target: figure.item; property: "down"; value: hanger.down; when: figure.status === Loader.Ready }
        Binding { target: figure.item; property: "speaking"; value: hanger.spoken !== null && ApStage.speaking; when: figure.status === Loader.Ready }
        // A core is one of the staff, carries itself like it and looks to the pointer; its
        // motors are heard
        Binding { target: figure.item; property: "who"; value: hanger.kept; when: figure.status === Loader.Ready && hanger.sheet.coreModel !== "" }
        Binding { target: figure.item; property: "lift"; value: 11; when: figure.status === Loader.Ready && hanger.sheet.coreModel !== "" && !figure.carried }
        Binding { target: figure.item; property: "watching"; value: hanger.pointerThere; when: figure.status === Loader.Ready && hanger.sheet.coreModel !== "" }
        Binding { target: figure.item; property: "lookX"; value: (hanger.pointerAt.x - hanger.x - figure.width / 2) / (hanger.sheet.width * 0.4); when: figure.status === Loader.Ready && hanger.sheet.coreModel !== "" }
        Binding { target: figure.item; property: "lookY"; value: (hanger.pointerAt.y - hanger.y - figure.height * 0.6) / (hanger.sheet.height * 0.5); when: figure.status === Loader.Ready && hanger.sheet.coreModel !== "" }
        Connections { target: figure.item; ignoreUnknownSignals: true; function onMoved(kind, size) { ApMotors.moved(hanger.kept, kind, size, figure.item.speaking === true) } }
    }
    // The alert it hangs there for, while nobody speaks: written beside it as a note
    ApNote {
        id: tag
        readonly property bool on: hanger.alert !== null && hanger.spoken === null && hanger.kept === hanger.alert.who
        x: hanger.noted.x - hanger.x + hanger.sheet.inset
        y: hanger.noted.y + hanger.sheet.inset
        width: hanger.noted.width - hanger.sheet.inset
        tone: ApStyle.orangeText
        apart: true
        lead: hanger.alert ? hanger.alert.lead : ""
        said: hanger.alert ? hanger.alert.facts : ""
        opacity: on ? Math.max(0, hanger.down * 2 - 1) : 0
        Behavior on opacity { NumberAnimation { duration: ApStyle.ms(200) } }
    }
    // The rule its words stand on, as under every note
    ApRule { opacity: tag.opacity; x: hanger.rule.x; y: hanger.rule.y; width: hanger.rule.width }
    TapHandler { enabled: hanger.spoken === null; onTapped: hanger.seen += 1 }
}
