// What the staff has to say, as the note of the staff (ApNoteStaff) and their own slide
// (ApSlideStaff) tell it: the messages that are not read yet, the newest first.
import QtQuick

ApNoteBase {
    id: crew

    readonly property var all: ap.staff.slice().sort((a, b) => (b.created_at || "").localeCompare(a.created_at || ""))
    function channelOf(m) { return (m && m.channel) || "glados" }
    function nameOf(m) { return ap.names[channelOf(m)] || channelOf(m) }
    /// The stage reads this message aloud now
    function saidNow(m) {
        return !!m && ApStage.speaking && ApStage.caption !== null && ApStage.caption.who === channelOf(m) && ApStage.caption.text === (m.text || "")
    }
}
