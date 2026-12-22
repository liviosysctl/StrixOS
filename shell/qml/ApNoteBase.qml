// What every kind of note on Aperture's slide has in common, on the slide (ApNoteTodos,
// ApNoteToday, …) and as a slide of its own (ApSlideTodos, ApSlideToday, …): the model it reads,
// the tile it stands in, how it tells a number or a time, and its first words. ApContent picks
// the one a note needs.
import QtQuick

Item {
    id: base

    /// The model of Aperture (ApModel): the data and what can be done with it
    required property var ap
    /// { id, kind, title, w, h, plate }
    required property var tile
    /// It is a slide of its own and shows everything, with what can be done
    property bool detail: false
    /// The room kept free at the end of the first line, for what stands there over the note
    property real headRoom: 0
    /// Where the leader from this note into the building begins, or left of the note
    property point anchor: Qt.point(-1, -1)
    /// How far to the right of it the leader may begin as well: along the rule of the first words
    property real ledge: 0
    /// The first words of the note were pressed: its slide is wanted
    signal expand()

    /// The height a slide of its own is made for: it takes what it is given and lets its own
    /// lists scroll, so this is no more than what the sheet has for it (ApSheet)
    readonly property real fits: ApStyle.px(720)

    readonly property bool signedIn: ap.signedIn
    /// Midnight of today, in milliseconds
    readonly property real dayStart: new Date(ap.now.getFullYear(), ap.now.getMonth(), ap.now.getDate()).getTime()
    readonly property real dayLong: 86400000

    function clock(iso) { return iso ? Qt.formatDateTime(new Date(iso), "HH:mm") : "" }
    /// A small number as a word, as a sentence wants it
    function words(n) {
        const w = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"]
        return n >= 0 && n <= 12 ? w[n] : String(n)
    }
    function lower(s) { return s.charAt(0).toLowerCase() + s.slice(1) }
    /// "Laundry", "Laundry and Dinner", "Laundry, Dinner and Class"
    function listed(names) { return names.length < 2 ? names.join() : names.slice(0, -1).join(", ") + " and " + names[names.length - 1] }
    /// A text for a Text that knows markup
    function plain(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
}
