// The cards the stage builds on Aperture's slide (ApSheet): in their region under the speaker,
// one below the other, the newest at the foot, each in whole rows. Where the rows do not hold
// them all, the oldest fold to their head, and step back altogether if that is not enough. What
// stands there on the grid steps back while they are up.
import QtQuick
import "ApGrid.js" as Grid

Item {
    id: rail

    required property var sheet
    /// How many rows of the grid the region has
    required property int rows
    readonly property bool up: ApStage.cards.length > 0 && rail.sheet.ap.open
    /// The cards that have landed, by id
    property var seen: ({})
    readonly property var home: rail.sheet.region("stage")
    /// The height each card wants, open and folded, by id: they say it themselves
    property var wants: ({})
    readonly property real foldedH: ApStyle.px(76)
    /// Where each card stands in the region: { at, rows, folded, shown }, by its place in the list
    readonly property var plan: Grid.stack(rail.sheet.grid, ApStage.cards.map(c => rail.wants[c.id] || ApStyle.px(200)), rail.foldedH, rail.rows)
    /// The cards stand one under the other as tall as what they hold, fourteen apart, the
    /// first on the region's upper line; which fold and which step back the plan says
    readonly property real gap: ApStyle.px(14)
    readonly property var tops: {
        const out = []
        let y = 0
        ApStage.cards.forEach((c, i) => {
            const s = rail.plan[i]
            out.push(y)
            if (s && s.shown) y += (s.folded ? rail.foldedH : (rail.wants[c.id] || ApStyle.px(200))) + rail.gap
        })
        return out
    }
    /// What the cards take of the region together: the notes under that step back, no others
    readonly property rect takes: {
        let low = 0
        ApStage.cards.forEach((c, i) => {
            const s = rail.plan[i]
            if (s && s.shown) low = rail.tops[i] + (s.folded ? rail.foldedH : (rail.wants[c.id] || ApStyle.px(200)))
        })
        return Qt.rect(home.x, home.y, home.width, Math.min(home.height, low))
    }
    x: home.x
    y: home.y
    z: 24
    width: home.width
    height: home.height
    Repeater {
        model: ApStage.cards
        ApCard {
            id: one
            required property var modelData
            required property int index
            readonly property var spot: rail.plan[index] || { at: 0, rows: 1, folded: false, shown: false }
            readonly property var cell: Qt.rect(rail.x, rail.y + y, width, height)
            width: rail.width
            y: rail.tops[index] || 0
            height: Math.min(implicitHeight, rail.height - y)
            card: modelData
            folded: spot.folded
            built: ApStage.builtOf(modelData)
            tint: ApStyle.theme
            onDismissed: ApStage.removeCard(modelData.id)
            onOpenHeightChanged: rail.wants = Object.assign({}, rail.wants, { [modelData.id]: openHeight })
            Behavior on y { enabled: one.landed >= 1; NumberAnimation { duration: ApStyle.ms(260); easing.type: Easing.OutCubic } }
            Behavior on height { enabled: one.landed >= 1; NumberAnimation { duration: ApStyle.ms(260); easing.type: Easing.OutCubic } }
            // It lands from the right into its cells, once, and its corners light on their
            // crosses: a card that stood already stands
            property real landed: rail.seen[modelData.id] ? 1 : 0
            Component.onCompleted: {
                rail.wants = Object.assign({}, rail.wants, { [modelData.id]: openHeight })
                if (!rail.seen[modelData.id]) { rail.seen[modelData.id] = true; landed = 1 }
            }
            Behavior on landed { NumberAnimation { duration: ApStyle.ms(380); easing.type: Easing.OutCubic } }
            onLandedChanged: if (landed >= 1 && spot.shown) rail.sheet.land(cell)
            // And it leaves the way it came when the stage clears its cards
            property real away: ApStage.leaving ? 1 : 0
            Behavior on away { NumberAnimation { duration: ApStyle.ms(340); easing.type: Easing.InCubic } }
            opacity: spot.shown ? Math.min(1, landed * 1.5) * (1 - away) : 0
            visible: opacity > 0.01
            transform: Translate { x: (1 - one.landed + one.away) * ApStyle.px(120) }
        }
    }
}
