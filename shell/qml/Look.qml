// Where the shell puts its parts in the theme shown: the layout the theme engine writes into
// tokens.json from the layout.toml of the theme (packages/theme-engine/src/layout.rs). The gods
// have none, so the bar is on top; the guest theme of Desktop 0 moves it to the left as a rail,
// cuts the corners and opens Search beside the rail. The arrangements are provisional until the
// design system names them.
//
// The bar does not jump: `aside` runs from 0 (on top) to 1 (at the left), first the top bar lifts
// away (topGone), then the rail comes in (railIn). Everything that stands by the bar follows it.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Strix

Singleton {
    id: root

    property string bar: "top"
    property string shape: "round"
    property string search: "middle"

    readonly property bool side: bar === "left"
    readonly property bool cut: shape === "cut"
    readonly property bool searchSide: search === "side"

    /// What the rail takes from the left of the screen, with its margin
    readonly property int rail: 48 + Theme.space2

    property real aside: side ? 1 : 0
    Behavior on aside {
        NumberAnimation { duration: Theme.reducedMotion ? 1 : 2 * Theme.durSlow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
    }
    readonly property real topGone: Math.min(1, aside * 2)
    readonly property real railIn: Math.max(0, aside * 2 - 1)
    /// What the bars take from the screen right now, for what stands beside them
    readonly property real top: Theme.barHeight * (1 - topGone)
    readonly property real left: rail * railIn

    /// A part comes in after the ones before it: its share of `progress` (0 to 1), `turn` parts in
    function turn(progress, turn) { return Math.max(0, Math.min(1, progress * 2.2 - turn * 0.12)) }

    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/strix/theme/tokens.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let layout = {}
            try { layout = JSON.parse(text()).layout || {} } catch (e) {}
            root.bar = layout.bar === "left" ? "left" : "top"
            root.shape = layout.shape === "cut" ? "cut" : "round"
            root.search = layout.search === "side" ? "side" : "middle"
        }
    }
}
