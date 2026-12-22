// A source of values that several widgets share (the load of the processor, the disks, the weather).
// It reads only while somebody looks: every widget that shows it counts itself in with a Use, and
// with nobody there it stands still. However many widgets show it, it is read once.
import Quickshell

Singleton {
    /// How many look at it right now
    property int users: 0
    readonly property bool on: users > 0
}
