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
        line.call(method, params, done)
    }

    Loader {
        id: loader
        active: root.on
        sourceComponent: Backend {
            id: line
            service: "assistant"
            // The service may be away for good: ask again calmly
            retry: 15000
            onConnectedChanged: if (connected) ask(); else if (root.state !== "looking") root.state = "absent"
            Component.onCompleted: if (connected) ask()
            onFailed: (method, message) => { if (method === "status" || /not signed in/.test(message)) root.state = method === "status" ? "absent" : "signedout" }
            function ask() { call("status", {}, s => root.state = s && s.signed_in ? "ready" : "signedout") }
        }
    }
    // Nobody there at all: say so after a moment, not with the first try
    Timer { interval: 1500; running: root.on && root.state === "looking"; onTriggered: root.state = "absent" }
    // Signed in or out meanwhile
    Timer { interval: 30000; running: root.on && root.state === "signedout"; repeat: true; onTriggered: if (loader.item && loader.item.connected) loader.item.ask() }
}
