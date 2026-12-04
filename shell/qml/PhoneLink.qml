// The link to the phone as the shell sees it: the service <id>-link (packages/link) over its
// socket (Backend "link"). The bar, its quick panel and Settings › Phone read it from here.
pragma Singleton
import QtQuick
import Quickshell
import Strix
import Strix.Shell

Singleton {
    id: root

    /// What the service reports: name and key of this desktop, the paired phones, the pairing code
    property var status: ({ devices: [], pairing: null })
    /// Files on their way, the newest first
    property var transfers: []
    /// The name of the phone that paired last, for Settings to greet it
    property string paired: ""

    readonly property var devices: status.devices || []
    readonly property var phone: devices.find(d => d.connected) || null
    readonly property bool running: backend.connected

    function call(method, params, done) { backend.call(method, params, done) }
    function refresh() { backend.call("status", {}, result => root.status = result) }
    function ring() { backend.call("ring", {}) }
    function sendClipboard() { backend.call("send.clipboard", {}) }
    function startPairing() { root.paired = ""; backend.call("pair.start", {}, () => root.refresh()) }
    function stopPairing() { backend.call("pair.stop", {}) }
    function forget(fingerprint) { backend.call("forget", { fingerprint: fingerprint }) }

    function updateTransfer(t) {
        const list = root.transfers.slice()
        const i = list.findIndex(x => x.direction === t.direction && (x.id === t.id || (t.peer_id !== undefined && x.peer_id === t.peer_id)))
        if (i < 0) {
            if (t.state === "delivered") return
            list.unshift(t)
        } else {
            list[i] = Object.assign({}, list[i], t)
        }
        root.transfers = list.slice(0, 6)
    }

    Backend {
        id: backend
        service: "link"
        onConnectedChanged: if (connected) root.refresh()
        onEvent: (name, data) => {
            if (name === "status") root.status = data
            else if (name === "transfer") root.updateTransfer(data)
            else if (name === "paired") root.paired = data.name
        }
        onFailed: (method, message) => console.warn("Strix: link " + method + ": " + message)
    }
}
