// The notification server and its state, shared by the bar (the count) and the popups.
// Do not disturb keeps messages in the list but shows no popup, except critical ones.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Singleton {
    id: root

    /// Every message not dismissed yet, newest last
    readonly property var list: server.trackedNotifications.values
    readonly property int count: list.length
    property bool quiet: false
    /// No popups but critical ones: by hand (quiet) or while Livio plays (Play), then silent
    readonly property bool hushed: quiet || Play.active
    /// The panel with every message (Super N, the bell of the bar): one of Popups
    readonly property bool open: Popups.current === "notifications"
    /// The last forty messages that came, newest first, also the ones sent away since: the
    /// panel lists those under "Earlier". Kept until the session ends.
    property var history: []
    readonly property var earlier: history.filter(h => !list.some(n => n.id === h.id))

    /// The names under which the parts of Strix send messages: the shell (Power, System, Timer,
    /// Widgets), strix-desk (Capture, Files), the link to the phone and the network. An app may be
    /// called Files or Phone too, but it names its desktop entry, which notify-send does not
    readonly property var parts: ["Strix", "System", "Power", "Network", "Files", "Phone", "Capture", "Timer", "Widgets"]
    function own(n) { return n.desktopEntry === "" && root.parts.indexOf(n.appName) >= 0 }
    /// What the owl of such a message turns into (StrixMark): the sign the message names with its icon
    /// (--icon=strix-backup, packages/logo/icons.nix), else that of the part; "" is the owl itself
    readonly property var signs: ({ Power: "power", Network: "network", Files: "files", Capture: "albums" })
    function sign(n) {
        // notify-send gives the name of an icon as a hint
        const icon = n.hints["image-path"] || n.appIcon
        return icon.startsWith("strix-") ? icon.slice(6) : root.signs[n.appName] || ""
    }

    /// The sound of a message (Sounds): what Capture did (packages/desk, capture.rs says it in
    /// these words) and the timer of the desktop (DeskBoard) have their own; what is critical
    /// sounds twice, a battery almost empty (BatteryWatch) and a version that did not start
    /// (SystemWatch) among them
    function sound(n) {
        if (n.appName === "Capture") {
            if (n.summary === "Recording") return "record"
            if (n.summary === "Recording stopped") return "recorded"
            return n.summary === "Screenshot" ? "capture" : n.summary === "No text found" ? "error" : "copy"
        }
        if (n.appName === "Timer") return "timer"
        return n.urgency === NotificationUrgency.Critical ? "urgent" : "notify"
    }

    NotificationServer {
        id: server
        keepOnReload: false
        actionsSupported: true
        bodyMarkupSupported: false
        imageSupported: false
        onNotification: n => {
            n.tracked = true
            // A sound for what pops up: quiet keeps it silent unless the message is critical
            if (!Play.active && (!root.quiet || n.urgency === NotificationUrgency.Critical))
                Sounds.play(root.sound(n))
            root.history = [{ id: n.id, app: n.appName, summary: n.summary, body: n.body, at: Date.now() }]
                .concat(root.history).slice(0, 40)
            PhoneLink.notified(n.appName, n.summary, n.body)
        }
    }

    IpcHandler {
        target: "notifications"
        function toggle(): void { Popups.toggle("notifications", Popups.here()) }
        function quiet(): void {
            root.quiet = !root.quiet
            Sounds.switched(root.quiet)
            Pill.say("bell", root.quiet ? "Do not disturb is on" : "Do not disturb is off")
        }
        function clear(): void { root.clear() }
    }
    /// Sends all of them away and forgets the earlier ones. Gives back what brings the list back:
    /// they stand under "Earlier" then, without their buttons
    function clear() {
        const before = root.history
        for (const n of root.list.slice()) n.dismiss()
        root.history = []
        return () => root.history = root.history.concat(before).slice(0, 40)
    }
}
