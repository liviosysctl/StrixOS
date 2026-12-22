// The way from one page of a dialog to the next (ApPanel), as the menus of Portal 2 go it: every
// tile turns half round about its upright and shows the next page on its back, one column and one
// row after the other, from the left going on and from the right going back. What is in here is
// the dialog itself; while it turns, the tiles show pictures of it, the old page and the new one,
// which is there to be used already.
//   ApFlip { id: flip; columns: 8; rows: 6; tile: 70; Page { … } }
//   flip.turn(() => page = "log", false)
import QtQuick
import QtQuick.Window

Item {
    id: flip

    property int columns: 8
    property int rows: 6
    property real tile: ApStyle.px(70)
    /// How long one tile turns, and how much later the next one begins. The game takes 200 and 60;
    /// a panel one works with is not to be waited for
    property int turning: 190
    property int behind: 30
    readonly property bool turns: run.running || steps > 0
    default property alias page: held.data

    width: columns * tile
    height: rows * tile

    property bool backward: false
    /// It opens: there is nothing on the front of the tiles
    property bool empty: false
    /// How far the turn is, in ms
    property real t: 0
    readonly property real whole: turning + (columns + rows - 2) * behind
    property int steps: 0
    property var change: null

    /// Shows what `change` makes of the page
    function turn(change, back, opens) {
        run.stop()
        flip.change = change
        flip.backward = !!back
        flip.empty = !!opens
        flip.t = 0
        flip.steps = 1
        if (opens) flip.next(); else front.scheduleUpdate()
    }
    function next() {
        if (steps !== 1) return
        steps = 2
        if (change) change()
        change = null
        rear.scheduleUpdate()
    }
    NumberAnimation { id: run; target: flip; property: "t"; from: 0; to: flip.whole; duration: flip.whole }

    Item { id: held; anchors.fill: parent; opacity: flip.steps === 2 && !run.running && flip.empty ? 0 : 1 }
    // The two pictures. What is not seen is not drawn at all, so while they are wanted each is a
    // point in the corner of the dialog
    component Picture: ShaderEffectSource {
        sourceItem: held
        visible: flip.turns
        width: 1
        height: 1
        opacity: 0.01
        textureSize: Qt.size(Math.ceil(flip.width * Screen.devicePixelRatio), Math.ceil(flip.height * Screen.devicePixelRatio))
    }
    Picture { id: front; live: false; onScheduledUpdateCompleted: flip.next() }
    Picture {
        id: rear
        live: run.running
        hideSource: run.running
        onScheduledUpdateCompleted: if (flip.steps === 2) { flip.steps = 0; run.start() }
    }
    Repeater {
        model: run.running ? flip.columns * flip.rows : 0
        Item {
            id: one
            required property int index
            readonly property int c: index % flip.columns
            readonly property int r: Math.floor(index / flip.columns)
            /// 0 its front, 1 its back
            readonly property real p: Math.max(0, Math.min(1, (flip.t - ((flip.backward ? flip.columns - 1 - c : c) + r) * flip.behind) / flip.turning))
            readonly property bool turned: p >= 0.5
            x: c * flip.tile
            y: r * flip.tile
            width: flip.tile
            height: flip.tile
            clip: true
            visible: turned || !flip.empty
            transform: Rotation {
                origin.x: flip.tile / 2
                origin.y: flip.tile / 2
                axis { x: 0; y: 1; z: 0 }
                angle: (one.turned ? one.p * 180 - 180 : one.p * 180) * (flip.backward ? -1 : 1)
            }
            // Its part of the picture: an effect without a shader of its own shows its source
            ShaderEffect {
                x: -one.x
                y: -one.y
                width: flip.width
                height: flip.height
                property var source: one.turned ? rear : front
            }
        }
    }
}
