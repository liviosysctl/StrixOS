// What a note of the slide says (ApTile, ApSheet), by its kind, written and drawn as the
// investment slides of Aperture do it: the first words bold and slanted, the text running on
// after it, and beside it a picture in three dimensions that carries the figures, a leader from
// the words to a dot on what they are about. A count stands in the first words ("7 to-dos"),
// never in figures larger than the words. No frames, no plates. On the slide a note shows as
// much as its room holds; pressed, it becomes a slide of its own (`detail`) with the drawing
// large and everything there is to say and to do around it.
//   kind      on the slide        its own slide
//   todos     ApNoteTodos         ApSlideTodos      what is open, and the corridor to the way out
//   today     ApNoteToday         ApSlideToday      the day as a rail; the next seven days
//   system    ApNoteSystem        ApSlideSystem     this machine lifted apart
//   facility  ApNoteFacility      ApSlideFacility   how many machines run; every one, by rooms
//   staff     ApNoteStaff         ApSlideStaff      what the staff has to say
//   board     ApNoteBoard         ApNoteBoard       a plate GLaDOS put there
import QtQuick

Item {
    id: root

    /// The model of Aperture (ApModel): the data and what can be done with it
    required property var ap
    required property var tile
    property bool detail: false
    /// The room kept free at the end of the first line, for what stands there over the note
    property real headRoom: 0
    /// The first words of the note were pressed: its own slide is wanted
    signal expand()
    /// Where the leader of the note begins (to this machine in the building, to the building):
    /// a place in the note, or left of it where there is none; none while the note has not
    /// come on yet, so no leader hangs from a note that is not there
    readonly property point anchor: !detail && on && body.item ? body.item.anchor : Qt.point(-1, -1)
    readonly property real ledge: body.item ? body.item.ledge : 0
    /// How high everything it has to show is: its own slide scrolls where that is more than fits
    readonly property real wanted: body.item ? body.item.implicitHeight : 0

    // When the sheet has come down (ApStage.wave) a note comes on as a sign does: it flickers
    // once and stands. Notes further right and lower come a little later.
    readonly property bool lit: ApStage.wave >= 1
    property bool on: lit
    property real glow: lit ? 1 : 0
    onLitChanged: {
        if (detail) return
        flicker.stop()
        on = false
        glow = 0
        if (lit) flicker.start()
    }
    SequentialAnimation {
        id: flicker
        PauseAnimation { duration: ApStyle.ms(260 + Math.min(700, 45 * ((root.tile.x || 0) + 1.5 * (root.tile.y || 0)))) }
        PropertyAction { target: root; property: "on"; value: true }
        NumberAnimation { target: root; property: "glow"; to: 0.85; duration: ApStyle.ms(40) }
        NumberAnimation { target: root; property: "glow"; to: 0.12; duration: ApStyle.ms(50) }
        NumberAnimation { target: root; property: "glow"; to: 0.7; duration: ApStyle.ms(40) }
        NumberAnimation { target: root; property: "glow"; to: 0.3; duration: ApStyle.ms(70) }
        NumberAnimation { target: root; property: "glow"; to: 1; duration: ApStyle.ms(160); easing.type: Easing.OutCubic }
    }

    readonly property var notes: ({ todos: "ApNoteTodos", today: "ApNoteToday", system: "ApNoteSystem", facility: "ApNoteFacility", staff: "ApNoteStaff" })
    readonly property var slides: ({ todos: "ApSlideTodos", today: "ApSlideToday", system: "ApSlideSystem", facility: "ApSlideFacility", staff: "ApSlideStaff" })
    readonly property string file: ((detail ? slides : notes)[tile.kind] || "ApNoteBoard") + ".qml"
    onFileChanged: show()
    Component.onCompleted: show()
    function show() { body.setSource(Qt.resolvedUrl(file), { ap: ap, tile: Qt.binding(() => root.tile), detail: detail, headRoom: Qt.binding(() => root.headRoom) }) }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentHeight: body.height
        clip: interactive
        interactive: root.detail && contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds

        Loader {
            id: body
            width: scroll.width
            height: root.detail ? Math.max(root.height, root.wanted) : root.height
            opacity: root.glow
        }
        Connections {
            target: body.item
            function onExpand() { root.expand() }
        }
    }
}
