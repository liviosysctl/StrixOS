// One message of a talk while it is open. Its text grows as it is written; the other parts change
// only when something in them did, so that what stands in the window is not drawn again.
import QtQuick

QtObject {
    id: root

    /// The number the service gave it; 0 until it has arrived there
    property int number: 0
    property string who: "me"
    property string at: ""
    property string text: ""
    /// queued, writing, done, stopped, failed; and here: sending, unsent
    property string state: "done"
    property string error: ""
    property string model: ""
    property string decided: ""
    property real took: 0
    property real cost: 0
    property var passages: []
    property var files: []
    property var steps: []
    property var sources: []
    /// { title, text, verb }, or null: also when what is asked has no title, then the PC does it by
    /// itself and there is nothing to decide
    property var asks: null

    readonly property bool mine: root.who === "me"
    /// Letters that have come and are not in the text yet (ChatSession joins them)
    property string coming: ""
    /// The steps are unfolded; kept here, so it stays so when the message is scrolled away and back
    property bool unfolded: false
    /// How high it was when it was last drawn
    property real tall: 0

    function take(m) {
        root.number = m.id || 0
        root.coming = ""
        for (const key of ["who", "at", "text", "state", "error", "model", "decided"]) root[key] = m[key] || ""
        for (const key of ["took", "cost"]) root[key] = m[key] || 0
        for (const key of ["passages", "files", "steps", "sources"]) root.part(key, m[key] || [])
        root.part("asks", m.asks && m.asks.title ? m.asks : null)
    }
    function part(key, value) { if (JSON.stringify(root[key]) !== JSON.stringify(value)) root[key] = value }
}
