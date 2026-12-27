// The sign of a thing that takes a while, in the colour of the text: its line between whole and points
// goes with the work, runs through again and again while nobody knows how far it is, and at the end
// the sign does its gesture. At rest it stands as any other.
//   WorkMark { width: 88; height: 88; sign: "backup"; working: page.running; share: page.part }
import QtQuick
import Strix

StrixMark {
    id: root

    property bool working: false
    /// How far it is, 0 to 1; -1 while nobody knows
    property real share: -1
    /// Where its line stands when nothing goes on: in the middle it is the sign as it is, at 1 all whole
    property real rest: 0.5

    ink: Theme.text
    // The words beside it say the same
    Accessible.ignored: true
    waiting: root.working && root.share < 0
    progress: root.working && root.share >= 0 ? root.share : root.rest
    onWorkingChanged: if (!root.working && !root.turning) root.act()
}
