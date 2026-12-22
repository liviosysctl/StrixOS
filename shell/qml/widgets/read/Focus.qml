// Working in rounds (pomodoro) on the timer of the desktop (DeskBoard): a stretch of work, a short
// break, and after the last round a long one. It names the timer and starts the next stretch when
// one is over, so the lens, the timer widget and this all show the same countdown.
pragma Singleton
import QtQuick
import Quickshell
import qs

Singleton {
    id: root

    /// "work", "short" or "long"
    property string phase: "work"
    /// The round of work that runs or comes next, from 1
    property int round: 1
    property int rounds: 4
    /// Minutes, as the widget has them in its options
    property int work: 25
    property int brief: 5
    property int rest: 15

    /// The timer runs, or stands paused, for this
    readonly property bool active: DeskBoard.timerFor === "focus"
    readonly property bool running: active && DeskBoard.timerRunning
    readonly property int length: 60 * (phase === "work" ? work : phase === "short" ? brief : rest)
    readonly property int left: active ? DeskBoard.timerLeft : length
    readonly property string words: phase === "work" ? "Focus" : phase === "short" ? "Short break" : "Long break"

    function start() {
        if (root.active) { DeskBoard.timerRunning = true; return }
        DeskBoard.startFor("focus", root.phase === "work" ? "Focus, round " + root.round + " of " + root.rounds : root.words, root.length)
    }
    function toggle() { if (root.running) DeskBoard.timerRunning = false; else root.start() }
    /// On to the next stretch
    function next() {
        if (root.phase === "work") root.phase = root.round >= root.rounds ? "long" : "short"
        else {
            root.round = root.phase === "long" || root.round >= root.rounds ? 1 : root.round + 1
            root.phase = "work"
        }
    }
    function skip() {
        const ran = root.running
        if (root.active) DeskBoard.resetTimer()
        root.next()
        if (ran) root.start()
    }
    function reset() {
        if (root.active) DeskBoard.resetTimer()
        root.phase = "work"
        root.round = 1
    }

    Connections {
        target: DeskBoard
        function onTimerOver(who) {
            if (who !== "focus") return
            const was = root.words
            root.next()
            Quickshell.execDetached(["notify-send", "--app-name=Timer", was + " is over", root.phase === "work" ? "Round " + root.round + " of " + root.rounds + " begins" : root.words + ", " + root.length / 60 + " minutes"])
            root.start()
        }
    }
}
