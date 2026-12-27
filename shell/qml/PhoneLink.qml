// The link to the phone as the shell sees it: the service <id>-link (packages/link) over its
// socket (Backend "link"). The bar, its quick panel and Settings › Phone read it from here.
// The service also hears from here what only the shell knows: whether the lock screen is up, and
// every notification that comes; it passes those on to the phone while the screen is locked. It
// hears how long nobody was at the desktop too: late, it asks the phone whether to turn off.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland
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
    /// The inbox: what the phone left for this desktop, newest first, and how many are new
    property var inbox: ({ items: [], unread: 0 })
    /// The lock screen is up (set by shell.qml)
    property bool locked: false
    /// Seconds without a key and a pointer, in the steps the service counts in
    readonly property int unused: longAway.isIdle ? 1800 : away.isIdle ? 300 : 0
    /// The question in the evening: the hour it is asked from (null: never) and its plan
    property var evening: ({ from: null, plan: null, left: null })
    /// The desktop is about to turn off, as the phone was asked: seconds left, -1 when it is not
    property int turnsOffIn: -1
    property real offAt: 0
    /// The owner's finger opens the lock screen right now: set up, at home, and the password was
    /// typed today
    readonly property bool unlocks: status.unlock?.ready === true
    /// The question of the lock screen is over; why it stays shut, in words for the owner
    signal unlockOver(bool unlocked, string why)
    /// The phone switched staying awake (the cup of the bar follows)
    signal awakeSet(bool on)
    /// A call the service refused, with why (Settings shows it where it matters)
    signal problem(string method, string message)

    readonly property var devices: status.devices || []
    readonly property var phone: devices.find(d => d.connected) || null
    readonly property bool running: backend.connected
    /// The phone is this desktop's microphone right now (a source "Phone microphone")
    readonly property bool microphone: status.microphone === true

    function call(method, params, done) { backend.call(method, params, done) }
    function refresh() { backend.call("status", {}, result => root.status = result) }
    function ring() { backend.call("ring", {}, () => Pill.say("smartphone", "The phone rings")) }
    function sendClipboard() { backend.call("send.clipboard", {}, () => Pill.say("clipboard", "Sent to the phone")) }
    function startPairing() { root.paired = ""; backend.call("pair.start", {}, () => root.refresh()) }
    function stopPairing() { backend.call("pair.stop", {}) }
    function forget(fingerprint) { backend.call("forget", { fingerprint: fingerprint }) }
    /// An item of the inbox: a link or a file opens, a note is copied
    function inboxUse(item) {
        if (item.kind !== "text") backend.call("inbox.open", { id: item.id })
        else backend.call("inbox.copy", { id: item.id }, () => { Sounds.play("copy"); Pill.say("clipboard", "Copied") })
    }
    function inboxRemove(id) { backend.call("inbox.remove", { id: id }) }
    function inboxClear() { backend.call("inbox.clear", {}) }
    /// Stays on after all
    function keepOn() { backend.call("evening.cancel", {}, result => root.hearEvening(result)) }
    /// From which hour the phone is asked, null for never
    function askFrom(hour) { backend.call("evening.set", hour === null ? { off: true } : { hour: hour }, result => root.hearEvening(result)) }
    function inboxSeen() { if (root.inbox.unread > 0) backend.call("inbox.seen", {}) }
    /// A notification that came; the service keeps it for a paired phone that is not there now
    function notified(app, summary, body) {
        if (root.locked && root.devices.length > 0) backend.call("notice.desktop", { app: app, summary: summary, body: body })
    }

    // Without a number, so what is told keeps its order: calls with one run side by side, and
    // "nobody is there" would now and then come after "somebody is back"
    function tellPresence() {
        if (!backend.connected) return
        backend.write(JSON.stringify({ method: "presence", params: { locked: root.locked, unused: root.unused } }) + "\n")
        backend.flush()
    }
    onLockedChanged: tellPresence()
    onUnusedChanged: tellPresence()
    IdleMonitor { id: away; timeout: 300; respectInhibitors: false }
    IdleMonitor { id: longAway; timeout: 1800; respectInhibitors: false }

    Timer {
        interval: 250
        repeat: true
        triggeredOnStart: true
        running: root.running && root.evening.plan?.state === "counts"
        onTriggered: root.turnsOffIn = Math.max(0, Math.ceil((root.offAt - Date.now()) / 1000))
        onRunningChanged: if (!running) root.turnsOffIn = -1
    }
    function hearEvening(evening) {
        // The end first: the count begins with it
        if (evening.left !== null) root.offAt = Date.now() + evening.left * 1000
        root.evening = evening
    }

    function updateTransfer(t) {
        const list = root.transfers.slice()
        const i = list.findIndex(x => x.direction === t.direction && (x.id === t.id || (t.peer_id !== undefined && x.peer_id === t.peer_id)))
        if (i < 0) {
            if (t.state === "delivered") return
            list.unshift(t)
        } else {
            // A file sent from here has reached the phone
            if (t.state === "delivered" && list[i].state !== "delivered") Sounds.play("done")
            list[i] = Object.assign({}, list[i], t)
        }
        root.transfers = list.slice(0, 6)
    }

    Backend {
        id: backend
        service: "link"
        onConnectedChanged: if (connected) {
            root.refresh()
            root.tellPresence()
            backend.call("inbox", {}, result => root.inbox = result)
            backend.call("evening", {}, result => root.hearEvening(result))
        }
        onEvent: (name, data) => {
            if (name === "status") root.status = data
            else if (name === "transfer") root.updateTransfer(data)
            else if (name === "paired") root.paired = data.name
            else if (name === "awake") root.awakeSet(data.on)
            // It asks before it turns the desktop off: what it heard long ago may be of a shell that fell over
            else if (name === "presence") root.tellPresence()
            else if (name === "unlock.over") root.unlockOver(data.unlocked, data.why || "")
            else if (name === "inbox") root.inbox = data
            else if (name === "evening") root.hearEvening(data)
        }
        onFailed: (method, message) => {
            console.warn("Strix: link " + method + ": " + message)
            root.problem(method, message)
        }
    }
}
