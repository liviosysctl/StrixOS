// The one beat of the widgets, every two seconds. All that is measured is read on it and shown
// together a moment later, so a desktop full of widgets draws one new picture per beat and not one
// for every value: each new picture makes the compositor blur everything over the desktop again.
// A reader connects to it while somebody looks: onRead loads its files again, onShow publishes.
pragma Singleton
import QtQuick

Reader {
    id: root

    /// Read the files again
    signal read()
    /// What they held is there: publish it
    signal show()
    /// Beats since the start, for what needs only every second or fifth one
    property int beats: 0

    /// Somebody came who has nothing to show yet: a beat now and one shortly after, as a load is
    /// the difference of two looks
    function hurry() { if (root.on) { beat.restart(); soon.restart() } }

    Timer {
        id: beat
        interval: 2000
        running: root.on
        repeat: true
        triggeredOnStart: true
        onTriggered: { root.beats += 1; root.read(); settle.restart() }
    }
    Timer { id: soon; interval: 600; onTriggered: if (root.on) { root.read(); settle.restart() } }
    Timer { id: settle; interval: 60; onTriggered: root.show() }
}
