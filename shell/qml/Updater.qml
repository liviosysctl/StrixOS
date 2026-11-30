// The update of the distribution, from the bar and from Settings: first the password in the
// shell's own window (polkit, Authenticate.qml), then the update runs as a service of the machine
// (strix-update.service) and a terminal shows it as it goes. Cancelled, nothing runs and no
// terminal opens. The service goes on when the terminal is closed, and through the restart of
// the shell at its end.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    /// The password is being asked or the start is under way
    readonly property bool starting: starter.running

    function start() {
        if (starter.running) return
        // A second earlier: the clocks of the shell and of systemd round apart
        starter.since = Math.floor(Date.now() / 1000) - 1
        starter.running = true
    }

    Process {
        id: starter
        property int since: 0
        command: ["systemctl", "start", "--no-block", "strix-update.service"]
        onExited: code => {
            if (code !== 0) return
            // In its own scope, so it outlives the restart of the shell that ends the update
            Quickshell.execDetached(["uwsm", "app", "--", "ghostty", "--title=Update", "--wait-after-command=true",
                "-e", "strix-update", "--watch", String(starter.since)])
        }
    }
}
