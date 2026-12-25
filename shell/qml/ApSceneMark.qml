// What the stage marks on the building (ApStage.focus, ApScene): one machine, with rings that
// spread on the floor around it, a dotted post from its top and a note at the end of it, written
// while one watches. The note stands beside the building where there is a place.
import QtQuick

Item {
    id: mark

    required property var scene
    readonly property var cue: ApStage.focus
    property var last: null
    onCueChanged: if (cue) { last = cue; written.restart() }
    /// What the note keeps clear of besides what the sheet names, in the slide's coordinates
    property alias others: place.others
    /// Where its machine stands ({ name, u, v, top }), or null
    readonly property var seat: last ? scene.seatOf(last.machine) : null
    readonly property string name: seat ? seat.name : ""
    readonly property bool down: { const b = seat ? scene.find(seat.name) : null; return b !== null && b.state === "down" }
    /// The note, in the coordinates of the drawing
    readonly property rect spot: place.spot
    readonly property bool shows: visible && seat !== null
    readonly property color tint: ApStyle.mood(last ? last.tone : "info")
    readonly property point foot: seat ? scene.at(seat.u + 0.5, seat.v + 0.5, 0) : Qt.point(0, 0)
    property real typed: 0
    NumberAnimation { id: written; target: mark; property: "typed"; from: 0; to: 1; duration: ApStyle.ms(500 + (mark.last ? mark.last.note.length * 30 : 0)) }
    opacity: cue !== null && seat && !scene.quiet ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: ApStyle.ms(260) } }

    // The rings on the floor, where the building is drawn: a circle there is this ellipse in
    // the picture. In three dimensions they lie on the floor themselves (ApScene3D)
    Repeater {
        model: mark.scene.flat ? 3 : 0
        Rectangle {
            id: ring
            required property int index
            property real grow: 0
            readonly property real r: mark.scene.plan.k * (0.8 + grow * 0.9)
            x: mark.foot.x - width / 2
            y: mark.foot.y - height / 2
            width: 2 * r * mark.scene.fall.ux * 1.414
            height: 2 * r * mark.scene.fall.uy * 1.414
            radius: height / 2
            color: "transparent"
            border.width: ApStyle.leader
            border.color: mark.tint
            opacity: (1 - grow) * 0.9
            SequentialAnimation on grow {
                loops: Animation.Infinite
                running: mark.visible && !ApStyle.calm
                PauseAnimation { duration: ring.index * 520 }
                NumberAnimation { from: 0; to: 1; duration: 1560; easing.type: Easing.OutCubic }
                PauseAnimation { duration: (2 - ring.index) * 520 }
            }
        }
    }
    // Its size is that of the whole note, so it does not move while the note is written
    ApText { id: wholeName; visible: false; kind: "title"; elide: Text.ElideNone; text: mark.name }
    ApText {
        id: wholeNote
        visible: false
        width: Math.min(implicitWidth, ApStyle.px(340))
        kind: "body"; wrapMode: Text.Wrap; maximumLineCount: 4
        text: ApStyle.unwidowed(mark.last ? mark.last.note : "")
    }
    ApPlace {
        id: place
        scene: mark.scene
        box: mark.seat
        wide: Math.max(ApStyle.px(180), Math.min(ApStyle.px(380), Math.max(wholeName.implicitWidth, wholeNote.width) + ApStyle.px(14 + 14)))
        high: wholeName.implicitHeight + ApStyle.px(2) + (wholeNote.text !== "" ? wholeNote.implicitHeight : 0) + 2 * ApStyle.px(14)
    }
    ApPost {
        dotted: true
        from: mark.scene.tipOf(mark.seat, mark.down, place.above)
        to: Qt.rect(plate.x, plate.y, plate.width, plate.height)
    }
    Item {
        id: plate
        x: place.spot.x
        y: place.spot.y
        width: place.wide
        height: place.high
        Behavior on x { enabled: mark.visible; NumberAnimation { duration: ApStyle.ms(240); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: mark.visible; NumberAnimation { duration: ApStyle.ms(240); easing.type: Easing.OutCubic } }
        scale: mark.cue ? 1 : 0.9
        transformOrigin: Item.BottomLeft
        Behavior on scale { NumberAnimation { duration: ApStyle.ms(260); easing.type: Easing.OutBack } }
        // It stands on the card of the slides' "FACT:" notes, pale glass with a light inner
        // edge; what it is about is said by the rings around the machine. Over the building the
        // glass is nearly closed: the names of the machines behind would run through its words
        Rectangle {
            anchors.fill: parent
            radius: ApStyle.cardRound
            color: Qt.rgba(ApStyle.card.r, ApStyle.card.g, ApStyle.card.b, place.clear ? ApStyle.card.a : 0.96)
            border.width: Math.max(1, Math.round(2 * ApStyle.u))
            border.color: ApStyle.cardEdge
        }
        Column {
            x: ApStyle.px(14)
            y: ApStyle.px(14)
            width: parent.width - x - ApStyle.px(14)
            spacing: ApStyle.px(2)
            ApText { kind: "title"; elide: Text.ElideNone; color: mark.last && (mark.last.tone === "alert" || mark.last.tone === "bad") ? ApStyle.orangeText : ApStyle.ink; text: mark.name }
            ApText {
                width: Math.min(implicitWidth, ApStyle.px(340))
                kind: "body"
                color: ApStyle.inkSoft
                wrapMode: Text.Wrap
                maximumLineCount: 4
                readonly property string all: mark.last ? ApStyle.held(mark.last.note) : ""
                text: ApStyle.wholeTyped(all, Math.ceil(all.length * mark.typed)) + (mark.typed < 1 ? "▌" : "")
                visible: all !== ""
            }
        }
    }
}
