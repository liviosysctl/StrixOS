// The first words of a note and the sentence that runs on after them (ApNote), on a rule: every
// note of the slide begins the same way, on the edge of its column, and what belongs to it stands
// under the rule. Where a note is about something in the building the rule goes on as its leader.
// Pressed, the words open what the note is about as a slide of its own.
//   ApHead { note: base; lead: "7 to-dos"; said: "stand between you and the way out." }
import QtQuick

ApNote {
    id: head

    /// The note it stands in (ApNoteBase)
    required property var note
    /// Its own slide has no rule: there the words are the heading of a page
    readonly property bool ruled: !note.detail
    /// Where the rule lies, and where what stands under it begins
    readonly property real rule: height + ApStyle.px(5)
    readonly property real foot: rule + ApStyle.px(12)

    width: note.detail ? Math.min(note.width - note.headRoom, measure) : note.width - note.headRoom
    ApRule { visible: head.ruled; y: head.rule; width: head.note.width; opens: over.hovered }
    HoverHandler { id: over; enabled: !head.note.detail; cursorShape: Qt.PointingHandCursor }
    TapHandler { enabled: !head.note.detail; onTapped: head.note.expand() }
}
