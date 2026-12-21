// The person of the diagrams of Aperture: a jointed figure of round parts, drawn in the pen of
// ApStyle. It stands, walks, cheers, carries a box or sits; `size` is its height.
//   ApMan { size: 60; pose: "walk" }
import QtQuick

Item {
    id: man

    property real size: 60
    /// stand, walk, cheer, carry, sit, shrug
    property string pose: "stand"
    property color fill: ApStyle.ink
    property color stroke: ApStyle.draw
    /// It looks to the left
    property bool mirrored: false

    // The angles of the limbs, in degrees from hanging straight down (to the front is less than
    // nothing): the arm in front and behind with their forearms, the legs with their shins.
    // `spread` is 1 where it is seen from the front, so shoulders and hips stand apart.
    readonly property var poses: ({
        stand: { armA: 9, foreA: -5, armB: -9, foreB: 5, legA: 4, shinA: 0, legB: -4, shinB: 0, lean: 0, drop: 0, spread: 1 },
        walk: { armA: -34, foreA: -30, armB: 30, foreB: -12, legA: -27, shinA: 8, legB: 22, shinB: 34, lean: 4, drop: 0, spread: 0 },
        cheer: { armA: 140, foreA: 18, armB: -140, foreB: -18, legA: 7, shinA: 0, legB: -7, shinB: 0, lean: 0, drop: 0, spread: 1 },
        carry: { armA: -58, foreA: -34, armB: -46, foreB: -40, legA: -24, shinA: 8, legB: 22, shinB: 30, lean: 3, drop: 0, spread: 0 },
        sit: { armA: -34, foreA: -58, armB: -24, foreB: -62, legA: -86, shinA: 86, legB: -80, shinB: 82, lean: 0, drop: 0.22, spread: 0 },
        shrug: { armA: 28, foreA: 112, armB: -28, foreB: -112, legA: 4, shinA: 0, legB: -4, shinB: 0, lean: 0, drop: 0, spread: 1 }
    })
    readonly property var p: poses[pose] || poses.stand
    readonly property real limb: size * 0.075
    readonly property real headD: size * 0.19
    readonly property real neck: size * 0.025
    readonly property real torsoW: size * 0.17
    readonly property real torso: size * 0.3
    readonly property real upper: size * 0.265
    readonly property real armLen: size * 0.19
    readonly property real shoulder: p.spread * (torsoW / 2 + limb * 0.35)
    readonly property real hip: p.spread * (torsoW / 2 - limb / 2)

    width: size * 0.6
    height: size
    transform: Scale { origin.x: man.width / 2; xScale: man.mirrored ? -1 : 1 }

    // The figure is drawn twice, once a pen wider in the colour of the line and over it in the
    // colour of its fill: so it has one outline and no seams where its parts meet
    component Part: Rectangle {
        id: part
        property real len
        property real angle
        property real grow
        x: -width / 2
        y: -grow
        width: man.limb + 2 * grow
        height: len + 2 * grow
        radius: width / 2
        antialiasing: true
        transform: Rotation { origin.x: part.width / 2; origin.y: part.grow + man.limb / 2; angle: part.angle }
    }
    component Limb: Part {
        id: first
        property real bend
        Part { x: 0; y: first.len - man.limb; len: first.len; angle: first.bend; grow: first.grow; color: first.color }
    }
    component Body: Item {
        id: shape
        property real grow
        property color colour
        x: man.width / 2
        y: man.size * man.p.drop + ApStyle.pen
        rotation: man.p.lean
        transformOrigin: Item.Top
        Limb { x: man.shoulder - width / 2; y: man.headD + man.neck + man.limb * 0.15 - grow; len: man.armLen; angle: man.p.armB; bend: man.p.foreB; grow: shape.grow; color: shape.colour }
        Limb { x: man.hip - width / 2; y: man.headD + man.neck + man.torso - man.limb - grow; len: man.upper; angle: man.p.legB; bend: man.p.shinB; grow: shape.grow; color: shape.colour }
        Limb { x: -man.hip - width / 2; y: man.headD + man.neck + man.torso - man.limb - grow; len: man.upper; angle: man.p.legA; bend: man.p.shinA; grow: shape.grow; color: shape.colour }
        Limb { x: -man.shoulder - width / 2; y: man.headD + man.neck + man.limb * 0.15 - grow; len: man.armLen; angle: man.p.armA; bend: man.p.foreA; grow: shape.grow; color: shape.colour }
        Rectangle {
            x: -width / 2
            y: man.headD + man.neck - shape.grow
            width: man.torsoW + 2 * shape.grow
            height: man.torso + 2 * shape.grow
            radius: width * 0.45
            color: shape.colour
            antialiasing: true
        }
        Rectangle {
            x: -width / 2
            y: -shape.grow
            width: man.headD + 2 * shape.grow
            height: width
            radius: width / 2
            color: shape.colour
            antialiasing: true
        }
    }

    Body { grow: ApStyle.pen; colour: man.stroke }
    Body { grow: 0; colour: man.fill }
}
