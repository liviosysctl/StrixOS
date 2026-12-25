// The turret of the lab's security in three dimensions, carried by the claw of Portal 2: the
// pincher that lowers turrets into GLaDOS's chamber, from the model import.sh of ApertureAssets
// made (its body, two arms and their fingers as parts of their own), with the turret's figure in
// its grip. The two are put together as the game puts them (sp_a2_core): the claw's arms close on
// the turret's shell from the front and the back, its feet 106.6 units under the top of the
// claw's body, the turret 6 units behind the line of the cable. The arms stand where the fingers
// meet the shell, front and back, and go no deeper into it than a tenth of a unit.
//
// `down` says how far it has come: 0 above the picture, 1 hanging; the host moves it (900 ms
// down on ApStyle.lowering, 600 ms up), and that is all of its travel. What follows from the
// travel is a heavy thing's: the claw hangs from its cable at the top of its body, and the
// turret's weight lies behind the cable, so as it sets off and where it stops it swings, forward
// and a little to one side, and settles in a few seconds. It hangs there with the slow sway the
// game gives the claw. The cable above stays plumb.
//
// The turret in the grip is the polite one: its eye is lit and brightens with its voice, it opens
// its wings a little when it begins to speak and shuts them when it is done, and now and then the
// claw turns it on its cable to look about, slowly. It does not tip its head: its joints turn the
// whole shell, which the claw holds. As `front` it looks straight out of the screen at who sits
// there; else it turns towards `lookX` (-1 to 1, left to right) while `watching`. Whenever a
// motor runs, `moved` says which kind of move it was and how large (ApMotors decides what of that
// is heard).
//   ApClaw3D { model: "file:///…/Claw.qml"; turret: "file:///…/Turret.qml"; down: 1; speaking: true }
import QtQuick
import QtQuick3D

Item {
    id: claw

    property url model
    property url turret
    property real down: 1
    property bool speaking: false
    property bool front: false
    property real lookX: 0
    /// Where the pointer is up and down: the turret has no way to look there in the grip
    property real lookY: 0
    property bool watching: true
    /// The colour of its voice; the eye keeps the red of the model
    property color tint: ApStyle.eye("turrets")
    /// What hosts of a core set as well: who it is, and how loud its voice is right now (0 to 1,
    /// -1 where that is not known)
    property string who: "turrets"
    property real level: -1
    /// How much higher than its place it hangs, in the units of the models
    property real lift: 0
    /// Nothing moves by itself: for a picture of one pose (set `yaw`, `wings`, the swing)
    property bool still: ApStyle.calm
    onStillChanged: if (claw.still) { claw.swingX = 0; claw.swingZ = 0; claw.yaw = 0; claw.yawV = 0; claw.wings = 0 }
    /// More room around its item, in pixels: the picture is drawn there too, at the same place
    /// and size, so that what swings beyond the item is not cut off. Below it there is always
    /// some: where it stops, a little past its place, its feet reach the foot of the item
    property real roomLeft: 0
    property real roomRight: 0
    property real roomBottom: height * 0.12
    /// How many degrees from above the picture looks at it: level as on the sheet (a rig looks
    /// at the grip from above with it)
    property real elevation: 0
    readonly property bool ready: figure.status === Loader3D.Ready && held.status === Loader3D.Ready
    /// servo-s (it turns on its cable) or servo-m (its wings); size 0 to 1
    signal moved(string kind, real size)

    // ---------------------------------------------------------------- the measures
    /// Where the turret's feet are under the top of the claw's body, and how far behind the
    /// cable it hangs, in the units of both models (the game's)
    readonly property real below: 106.64
    readonly property real behind: 6
    /// The turret's model is in units of 1/0.0229358 of the game's
    readonly property real turretScale: 1 / 0.0229358
    /// How far the claw's arms are closed past the pose the model is in: three degrees open is
    /// where the fingers meet the shell (measured on the meshes)
    readonly property real grip: -3
    /// How far the turret's wings slide out of its shell when they open all the way: the
    /// figure is made with them out
    readonly property real wingTravel: 7.2
    /// How far its antenna is pushed into its shell, so that the tip is clear of the claw
    readonly property real antennaDown: 5.5
    /// What the picture shows, in units of the models around the top of the claw's body when it
    /// hangs: from `above` over it to `under` below it; the camera looks at the middle of that
    readonly property real above: 6
    readonly property real under: 126
    /// How far it travels: from hanging to wholly above the picture
    readonly property real travel: under + above + 14

    // ---------------------------------------------------------------- what moves
    /// The swing on the cable, in degrees: the feet towards the viewer, and to the side
    property real swingX: 0
    property real swingZ: 0
    property real swingXv: 0
    property real swingZv: 0
    /// To which side it swings out this time
    property real side: 1
    /// The turn on the cable, and where it wants to turn
    property real yaw: 0
    property real yawV: 0
    property real yawGoal: 0
    /// How far the wings are open, 0 (shut) to 1, and where they go
    property real wings: 0
    property real wingsV: 0
    property real wingsGoal: 0
    /// How bright the eye is
    property real lit: 1
    property real clock: 0
    property real voice: 0
    property real voiced: 0
    property real quiet: 0
    /// How much of the idle sway there is: none while it travels, all of it a while after
    property real calm: 0
    /// Where the claw was in the last frame, and how fast it went
    property real lastY: NaN
    property real lastV: 0
    /// Where it hangs now: the top of its body, in units of the models
    readonly property real hangY: claw.lift + (1 - claw.down) * claw.travel

    function rnd(a, b) { return a + Math.random() * (b - a) }
    function sound(kind, size) {
        if (claw.still || claw.down < 0.98 || !claw.visible) return
        claw.moved(kind, Math.max(0, Math.min(1, size)))
    }

    // It opens its wings a little when it begins to speak and shuts them when it is done
    onSpeakingChanged: {
        claw.wingsGoal = claw.speaking ? 0.45 : 0
        claw.sound(claw.speaking ? "wings-open" : "wings-shut", 0.55)
    }
    /// Turns on its cable to where it should look: straight out as `front`, else to the pointer
    function aim() {
        claw.yawGoal = !claw.front && claw.watching && claw.down > 0.001 ? Math.max(-1, Math.min(1, claw.lookX)) * 26 : 0
    }
    onFrontChanged: aim()
    onWatchingChanged: aim()
    // The pointer moves it only by a few degrees at a time: it is heavy and slow to turn
    onLookXChanged: if (Math.abs(Math.max(-1, Math.min(1, lookX)) * 26 - yawGoal) > 4) aim()
    onDownChanged: {
        // Gone up, it is straight and still again for the next time, and swings to another side
        if (down <= 0.001) {
            yaw = 0; yawV = 0; yawGoal = 0; swingX = 0; swingXv = 0; swingZ = 0; swingZv = 0
            side = Math.random() < 0.5 ? -1 : 1
        }
        else if (down >= 1) aim()
    }

    /// Now and then it looks about, slowly, and back: never as `front`
    Timer {
        running: claw.seen && !claw.still && claw.down > 0.98 && !claw.front
        interval: 5000
        repeat: true
        onTriggered: {
            interval = claw.rnd(4500, 8000)
            if (Math.random() > 0.45) return
            claw.yawGoal = Math.max(-30, Math.min(30, claw.yawGoal + (Math.random() < 0.5 ? -1 : 1) * claw.rnd(7, 12)))
            claw.sound("servo-s", 0.45)
            back.restart()
        }
    }
    Timer { id: back; interval: 1800; onTriggered: claw.aim() }

    /// Someone can see it: it is there, not drawn up, and not in a window that is hidden
    readonly property bool seen: visible && ready && down > 0.001 && Window.visibility !== Window.Hidden
    onSeenChanged: if (seen) { lastY = NaN; lastV = 0; calm = 0 }
    FrameAnimation {
        running: claw.seen && !claw.still
        onTriggered: claw.tick(Math.min(0.05, frameTime))
    }
    // (Worked out in plain numbers and written down once a frame, and only what one could see:
    // every property written has what is bound to it worked out again)
    function tick(dt) {
        if (dt <= 0) return
        const t = claw.clock + dt
        claw.clock = t
        // How fast it travels and how fast that changes: as the travel starts and stops,
        // the weight behind the cable swings it (a pendulum of 2.3 s, settled in about 4)
        const y = claw.hangY
        const v = isNaN(claw.lastY) ? 0 : (y - claw.lastY) / dt
        const push = Math.max(-2500, Math.min(2500, (v - claw.lastV) / dt))
        claw.lastY = y
        claw.lastV = v
        const w = 2 * Math.PI / 2.3, ww = w * w, drag = 2 * 0.16 * w, pushX = push * 0.024, pushZ = claw.side * push * 0.016
        const wingsC = 2 * 0.6 * Math.sqrt(90), yawTo = claw.yawGoal, wingsTo = claw.wingsGoal
        let sx = claw.swingX, sxv = claw.swingXv, sz = claw.swingZ, szv = claw.swingZv
        let yaw = claw.yaw, yawV = claw.yawV, wings = claw.wings, wingsV = claw.wingsV, left = dt
        while (left > 0) {
            const h = left < 0.004 ? left : 0.004
            left -= h
            sxv += (-ww * sx - drag * sxv - pushX) * h
            szv += (-ww * sz - drag * szv + pushZ) * h
            sx += sxv * h
            sz += szv * h
            // The turn on the cable is slow and heavy, the wings are quick and stop softly
            yawV += (9 * (yawTo - yaw) - 5.4 * yawV) * h
            yaw += yawV * h
            wingsV += (90 * (wingsTo - wings) - wingsC * wingsV) * h
            wings += wingsV * h
        }
        claw.swingX = sx; claw.swingXv = sxv; claw.swingZ = sz; claw.swingZv = szv
        if (Math.abs(yawTo - yaw) < 0.001 && Math.abs(yawV) < 0.001) { yaw = yawTo; yawV = 0 }
        if (Math.abs(wingsTo - wings) < 0.0001 && Math.abs(wingsV) < 0.0001) { wings = wingsTo; wingsV = 0 }
        claw.yaw = yaw; claw.yawV = yawV; claw.wings = wings; claw.wingsV = wingsV
        claw.calm += ((claw.down >= 0.999 ? 1 : 0) - claw.calm) * (1 - Math.exp(-dt / 1.5))
        // Its voice: as loud as it is said to be, else the flicker of someone talking
        let loud = 0
        if (claw.speaking) {
            if (claw.level >= 0) loud = claw.level
            else {
                claw.quiet -= dt
                if (claw.quiet <= 0) { claw.quiet = claw.rnd(0.07, 0.16); claw.voiced = Math.random() < 0.2 ? 0.1 : claw.rnd(0.35, 1) }
                loud = claw.voiced
            }
        }
        claw.voice += (loud - claw.voice) * (1 - Math.exp(-dt / 0.05))
        const lit = claw.speaking ? 0.9 + 0.7 * claw.voice : 0.9 + 0.08 * Math.sin(t * 1.3)
        if (Math.abs(lit - claw.lit) > 0.004) claw.lit = lit
        // The sway of the game's claw while it hangs (sway_idle), smaller: about a degree, slow
        const nx = -(sx + claw.calm * 0.7 * Math.sin(t * 2 * Math.PI / 3.4)), nz = sz + claw.calm * 0.5 * Math.sin(t * 2 * Math.PI / 4.7 + 1)
        // (a hundredth of a degree is less than a tenth of a pixel at its feet)
        if (Math.abs(nx - claw.hungX) > 0.01 || Math.abs(nz - claw.hungZ) > 0.01) { claw.hungX = nx; claw.hungZ = nz }
    }
    /// How it hangs from its cable now, in degrees; for a picture just as its swing is set
    property real hungX: 0
    property real hungZ: 0

    // ---------------------------------------------------------------- the picture
    View3D {
        x: -claw.roomLeft
        width: claw.width + claw.roomLeft + claw.roomRight
        height: claw.height + claw.roomBottom
        visible: claw.down > 0.001
        // Only a picture: the pointer goes through it to whatever it hangs before
        containmentMask: QtObject { function contains(point: point): bool { return false } }
        camera: eye
        environment: ApRoom3D {}
        // An eye that opens 30 degrees over the height of the item, at the middle of what the
        // picture shows; of what lies beyond the item it sees as much more as there is room
        Node {
            position: Qt.vector3d(0, (claw.above - claw.under) / 2, 0)
            eulerRotation.x: -claw.elevation
            FrustumCamera {
                id: eye
                readonly property real far: (claw.above + claw.under) / 2 / Math.tan(15 * Math.PI / 180)
                readonly property real step: 2 * clipNear * Math.tan(15 * Math.PI / 180) / Math.max(1, claw.height)
                z: far
                clipNear: 4
                clipFar: 2000
                top: step * claw.height / 2
                bottom: -step * (claw.height / 2 + claw.roomBottom)
                left: -step * (claw.width / 2 + claw.roomLeft)
                right: step * (claw.width / 2 + claw.roomRight)
            }
        }
        DirectionalLight { eulerRotation: Qt.vector3d(-38, -32, 0); brightness: 1.35 }
        DirectionalLight { eulerRotation: Qt.vector3d(12, 145, 0); brightness: 0.45 }

        // Where the cable meets the top of the claw's body; the cable itself stays plumb
        Node {
            id: hang
            y: claw.hangY
            eulerRotation.y: claw.yaw
            // The claw's arms lie along the depth of the picture, its eye looks to the side
            Node { id: rod; eulerRotation.y: -90 }
            // What hangs from the cable swings about its end
            Node {
                id: swing
                eulerRotation: claw.still ? Qt.vector3d(-claw.swingX, 0, claw.swingZ) : Qt.vector3d(claw.hungX, 0, claw.hungZ)
                Loader3D {
                    id: figure
                    eulerRotation.y: -90
                    source: claw.model
                    active: claw.model.toString() !== ""
                }
                // The turret in the grip, facing out of the picture
                Loader3D {
                    id: held
                    position: Qt.vector3d(0, -claw.below, -claw.behind)
                    scale: Qt.vector3d(claw.turretScale, claw.turretScale, claw.turretScale)
                    source: claw.turret
                    active: claw.turret.toString() !== ""
                    /// Where the wings stand in the figure (all the way out)
                    property var rest: null
                    /// The eye's material, to light it
                    property var eye: null
                    onLoaded: claw.join()
                }
            }
        }
    }

    // The parts of the claw and of the turret, once both are there
    function join() {
        const c = figure.item, t = held.item
        // The cable hangs from above, not from the claw
        if (c && c.cable && c.cable.parent !== rod) c.cable.parent = rod
        if (!t || held.rest) return
        if (t.wingL && t.wingR) held.rest = { left: t.wingL.x, right: t.wingR.x }
        held.eye = claw.findEye(t)
        // Its antenna would reach 4.6 units into the claw's body: it is pushed down into the
        // shell by the reach of the grip, so that its tip stays clear under the body
        const antenna = claw.findNode(t, "antenna_bone_020")
        if (antenna) antenna.z -= claw.antennaDown
    }
    function findNode(node, name) {
        for (const child of node.children) {
            if (child.objectName === name) return child
            const deeper = claw.findNode(child, name)
            if (deeper) return deeper
        }
        return null
    }
    function findEye(node) {
        for (const child of node.children) {
            if (child.materials !== undefined && child.materials.length > 0 && child.materials[0].objectName === "turret_eye")
                return child.materials[0]
            const deeper = claw.findEye(child)
            if (deeper) return deeper
        }
        return null
    }
    Connections { target: figure; function onLoaded() { claw.join() } }
    component Turn: Binding { when: claw.ready; restoreMode: Binding.RestoreNone }
    // The arms on the shell (a right arm closes turning clockwise, seen from the claw's eye)
    Turn { target: figure.item ? figure.item.armR : null; property: "eulerRotation"; value: Qt.vector3d(0, 0, -claw.grip) }
    Turn { target: figure.item ? figure.item.armL : null; property: "eulerRotation"; value: Qt.vector3d(0, 0, claw.grip) }
    // The wings slide out of the shell to its sides, as on the conveyor (ApScene3D)
    Turn { target: held.rest ? held.item.wingL : null; property: "x"; value: held.rest ? held.rest.left + claw.wingTravel * (1 - Math.max(0, claw.wings)) : 0 }
    Turn { target: held.rest ? held.item.wingR : null; property: "x"; value: held.rest ? held.rest.right - claw.wingTravel * (1 - Math.max(0, claw.wings)) : 0 }
    Turn { target: held.eye; property: "emissiveFactor"; value: Qt.vector3d(claw.lit, claw.lit, claw.lit) }
}
