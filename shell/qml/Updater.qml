// The update of the distribution as the shell knows it: what runs now, starting it, and going to
// another installed version. The bar, Settings and the widget start it here. How it goes is a page of
// its own (<id>-app update: a part of the window Strix, or a terminal), which opens with it. The
// password is asked in the shell's own window (Authenticate).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "JobWords.js" as Words

Singleton {
    id: root

    readonly property alias job: work
    readonly property bool starting: work.starting
    /// The update runs or goes back; nothing else may start
    readonly property bool busy: work.busy
    /// Another version may run now
    signal over()

    function page() { Quickshell.execDetached(["uwsm", "app", "--", "strix-app", "update"]) }

    /// The version that was asked for last, 0 for the newest
    property int going: 0
    function start() {
        root.page()
        root.going = 0
        work.start(["systemctl", "start", "--no-block", "strix-update.service"])
    }
    /// To an installed version by its number, back or forward
    function go(number) {
        root.going = number
        work.start(["systemctl", "start", "--no-block", "strix-generation@" + number + ".service"])
    }

    MachineJob {
        id: work
        name: "update"
        onOpened: root.page()
        onRefused: why => work.say(root.going === 0 ? "The update did not start" : "Version " + root.going + " did not start", why, false)
        onOver: state => {
            const words = Words.farewell(state, "")
            if (words) work.say(words.title, words.text, words.urgent)
            // The mark in the bar goes when there is nothing newer any more
            if (state.end.code === 0) check.running = true
            root.over()
        }
    }

    Process { id: check; command: ["strix-update", "check"] }
}
