// The line to strix-assistant for the chat. A Backend of StrixUI says what failed only by the name of
// the method; here every question knows its own answer and its own refusal, also when the line breaks
// while it waits.
//   link.ask("talk", { id: id }, talk => …, why => …)
import QtQuick
import Strix.Shell

Backend {
    id: root

    service: "assistant"
    /// What to do when a question is refused, by its number
    property var refusals: ({})

    function ask(method, params, done, refused) {
        const no = refused || (() => {})
        if (!root.connected) { no(root.plain("not connected")); return }
        const id = root.next
        root.refusals[id] = no
        root.call(method, params, answer => {
            delete root.refusals[id]
            if (done) done(answer)
        })
    }
    /// The words of an error without where in the program it happened
    function plain(message) {
        const words = String(message).trim()
        const m = words.charAt(0).toUpperCase() + words.slice(1) + (/[.?]$/.test(words) || words === "" ? "" : ".")
        return /not connected/.test(m) ? "The assistant of this computer does not answer."
            : /unknown method/.test(m) ? "This needs a newer assistant: update Strix."
            : /(timed? ?out|connect|dns|unreachable)/i.test(m) ? "The homelab does not answer." : m
    }

    // Backend forgets a question before it says that it failed: the one that is missing is the one
    onFailed: (method, message) => root.refuse(id => root.waiting[id] === undefined, message)
    onConnectedChanged: if (!root.connected) { root.waiting = {}; root.refuse(() => true, "not connected") }
    function refuse(which, message) {
        for (const id of Object.keys(root.refusals)) {
            if (!which(id)) continue
            const no = root.refusals[id]
            delete root.refusals[id]
            no(root.plain(message))
        }
    }
}
