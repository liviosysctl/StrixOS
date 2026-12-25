// The line a new thing is written into. The words stay until the homelab has the thing: when it
// does not answer, the field says so and keeps them, and Return tries again.
//   StrixAppAdd { store: root.store; placeholderText: "A new note"; make: text => ({ kind: "note", title: text }); onMade: thing => … }
import QtQuick
import Strix

TextField {
    id: root

    property var store: null
    /// The thing the words make; null when they make none
    property var make: text => null
    property bool busy: false
    /// A line of a thing is no longer than this, however wide the page is
    readonly property int widest: 420
    signal made(var thing)

    onTextChanged: root.error = ""
    onAccepted: {
        const words = root.text.trim()
        if (words === "" || root.busy) return
        const thing = root.make(words)
        if (!thing || !thing.title) { root.shake(); return }
        root.busy = true
        root.store.create(thing, made => {
            root.busy = false
            // Not what was typed on in the meantime
            if (root.text.trim() === words) root.text = ""
            Sounds.play("add")
            root.made(made)
        })
    }
    Connections {
        target: root.store
        function onFailed(method, message) {
            if (method !== "item_create" || !root.busy) return
            root.busy = false
            root.error = "Not saved. " + message
            root.shake()
        }
    }
}
