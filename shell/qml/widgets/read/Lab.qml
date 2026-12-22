// The line to strix-assistant, which holds the account of the Strix app: the calendar, the to-dos
// and the machines of the homelab come over it. Open only while a widget needs it.
pragma Singleton
import QtQuick
import Strix.Shell

Reader {
    id: root

    /// "looking" until it answered, "absent" without the service, "signedout", "ready"
    property string state: "looking"
    readonly property bool ready: state === "ready"

    /// The answer to a question, or null when it failed
    function call(method, params, done) {
        const line = loader.item
        if (!line || !line.connected) { if (done) done(null); return }
        const id = line.next
        if (done) root.asked[id] = done
        line.call(method, params, r => { delete root.asked[id]; if (done) done(r === undefined ? null : r) })
    }
    // Who waits for an answer, by the number of the question. The line drops one that failed without
    // a word to whoever asked: they are told null here
    property var asked: ({})
    function missed(line, all) {
        for (const id of Object.keys(root.asked)) {
            if (!all && line.waiting[id]) continue
            const done = root.asked[id]
            delete root.asked[id]
            done(null)
        }
    }

    Loader {
        id: loader
        active: root.on
        sourceComponent: Backend {
            id: line
            service: "assistant"
            // The service may be away for good: ask again calmly
            retry: 15000
            onConnectedChanged: {
                if (connected) { ask(); return }
                if (root.state !== "looking") root.state = "absent"
                root.missed(line, true)
            }
            Component.onCompleted: if (connected) ask()
            Component.onDestruction: root.missed(line, true)
            onFailed: (method, message) => {
                if (method === "status" || /not signed in/.test(message)) root.state = method === "status" ? "absent" : "signedout"
                root.missed(line, false)
            }
            function ask() { call("status", {}, s => root.state = s && s.signed_in ? "ready" : "signedout") }
        }
    }
    // Nobody there at all: say so after a moment, not with the first try
    Timer { interval: 1500; running: root.on && root.state === "looking"; onTriggered: root.state = "absent" }
    // Signed in or out meanwhile
    Timer { interval: 30000; running: root.on && root.state === "signedout"; repeat: true; onTriggered: if (loader.item && loader.item.connected) loader.item.ask() }
}
