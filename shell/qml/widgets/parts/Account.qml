// What a widget shows that lives from the Strix app while there is nothing to show from it: this PC
// is not signed in, its service does not answer, or there is just nothing there.
//   Account { state: Agenda.state; bare: Agenda.events.length === 0; what: "The calendar"; … }
import QtQuick
import Quickshell
import Strix

Nothing {
    id: root

    /// The state of the reader (Lab): looking, absent, signedout or ready
    property string from: "looking"
    /// It is signed in, and there is nothing
    property bool bare: false
    /// What it would show ("Your calendar")
    property string what: "This"
    /// The words when there is nothing
    property string rest: ""
    property string more: ""
    property string sign
    property bool brief: false

    visible: from === "signedout" || from === "absent" || from === "ready" && bare
    iconName: sign
    title: from === "signedout" ? "Not signed in" : from === "absent" ? "No answer" : rest
    text: brief ? "" : from === "signedout" ? what + " comes from the Strix app. Sign in there once." : from === "absent" ? "The service of the Strix app (strix-assistant) is not running." : more
    action: from === "signedout" && !brief ? "Sign in" : ""
    onTriggered: Quickshell.execDetached(["uwsm", "app", "--", "strix-planner"])
}
