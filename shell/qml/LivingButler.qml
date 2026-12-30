// The butler as he lives (packages/butler): everything he can do, drawn anew only while something in him moves and
// somebody can see it. ButlerFace loads this file by its name, so a system without the module still has a shell.
import QtQuick
import Strix
import StrixLiving as Living

Item {
    id: root

    /// Somebody can see him, and he may move
    property bool moves: true
    /// He comes out of the gold dust when he is first there
    property bool arrives: false
    readonly property alias pace: him.pace

    readonly property bool runs: root.moves && !Theme.reducedMotion && him.pace > 0 && view.seen
    onRunsChanged: count()
    property bool counted: false
    function count() {
        if (root.runs === root.counted) return
        root.counted = root.runs
        Butler.watched += root.runs ? 1 : -1
    }
    Component.onDestruction: if (root.counted) Butler.watched -= 1

    Living.LivingButler {
        id: him
        anchors.fill: parent
        ink: Theme.text
        accent: Theme.accent
        alert: Theme.alert
        arrives: root.arrives && root.moves && !Theme.reducedMotion
        lives: Butler.lives && !Theme.reducedMotion
        onSaw: Butler.seen()
    }
    // Whether he can be seen, as everything in the design system finds it out
    Loop { id: view; running: false }

    Component.onCompleted: { Butler.greet(line => him.tell(line)); root.settle() }
    Connections {
        target: Butler
        function onSaid(line) {
            if (!root.moves && line.startsWith("loud")) return
            him.tell(line)
            if (!root.runs) root.settle()
        }
    }
    /// Without motion he stands at once as he would after it
    function settle() { if (!root.runs) stand.restart() }
    onMovesChanged: root.settle()
    Timer {
        id: stand
        interval: 0
        onTriggered: if (!root.runs) for (let i = 0; i < 12; i++) him.tick(0.5)
    }

    // At rest he only breathes: half as many pictures are enough, and the window is not drawn in between
    Timer { interval: 40; repeat: true; running: root.runs && him.pace === 1; onTriggered: him.tick(0.04) }
    FrameAnimation { running: root.runs && him.pace === 2; onTriggered: him.tick(Math.min(0.1, frameTime)) }

    function tap(x, y) { him.tap(x, y) }
}
