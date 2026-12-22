// What a core of the staff does by itself (ApCore3D): the moves of the cast (ApCast says which one
// makes which, how often and how far), each a few goals for the springs of its parts
// (ApCore3D.to) and what follows on them a moment later.
import QtQuick

ApLife {
    id: life

    /// The figure (ApCore3D), and how it carries itself
    required property Item core
    readonly property var me: core.me

    function to(part, value) { life.core.to(part, value) }
    function face(much) { life.core.face(much) }
    function sound(kind, size) { life.core.sound(kind, size) }

    function blink() {
        to("lidTop", 1); to("lidBottom", 1)
        later(120, () => { to("lidTop", life.me.lids); to("lidBottom", life.me.lids * 0.85) })
        sound("blink", 0.4)
    }
    /// Which move turned it away last: only that one brings it back
    property int turns: 0

    /// One move of the cast (ApCast). `r` is how far this one goes. Every move goes somewhere,
    /// holds and comes back: no move turns back sooner than about a quarter of a second, so
    /// that nothing vibrates; only `dart` and `shimmy`, which are Anxiety's, are quicker
    function act(name) {
        const core = life.core, me = life.me
        const r = me.reach
        if (name === "glance") {
            if (core.follows && Math.random() < me.watch) face(1)
            // Looking out of the screen, only the eye wanders a little
            else if (core.front) { to("eyeX", rnd(-0.6, 0.6)); to("eyeY", rnd(-0.4, 0.4)) }
            else {
                core.faceYaw = rnd(-24, 24) * r; core.facePitch = rnd(-7, 9) * r
                to("yaw", core.faceYaw); to("pitch", core.facePitch); to("eyeX", rnd(-1, 1)); to("eyeY", rnd(-0.7, 0.7))
            }
            to("pupil", rnd(0.8, 1.2))
            sound("servo-s", 0.35)
        } else if (name === "tilt") {
            to("roll", side() * rnd(8, 15) * r)
            later(rnd(800, 1600), () => to("roll", 0))
            sound("servo-s", 0.4)
        } else if (name === "nod") {
            to("pitch", core.facePitch - 14 * r)
            later(300, () => to("pitch", core.facePitch))
            sound("nod", 0.5)
        } else if (name === "bow") {
            to("pitch", core.facePitch - 19 * r); to("lidTop", me.lids + 0.3)
            later(1000, () => { to("pitch", core.facePitch); to("lidTop", life.me.lids) })
            sound("servo-m", 0.5)
        } else if (name === "shake") {
            // No: once to each side, then back
            const s = side()
            to("yaw", core.faceYaw + s * 12 * r)
            later(340, () => to("yaw", core.faceYaw - s * 10 * r))
            later(700, () => to("yaw", core.faceYaw))
            sound("servo-m", 0.5)
        } else if (name === "flap") {
            const both = Math.random() < 0.5, up = rnd(14, 26) * r
            to("handleTop", me.handles + up); to("handleBottom", me.handles + (both ? up : -up * 0.6))
            later(rnd(380, 560), () => { to("handleTop", life.me.handles); to("handleBottom", life.me.handles) })
            sound("servo-s", 0.5)
        } else if (name === "fidget") {
            // Fiddles with its handles: one up, the other down, a little lean, then back
            const s = side()
            to("handleTop", me.handles + s * 12 * r); to("handleBottom", me.handles - s * 8 * r); to("roll", -s * 5 * r)
            later(rnd(450, 700), () => { to("handleTop", life.me.handles); to("handleBottom", life.me.handles); to("roll", 0) })
            sound("servo-s", 0.4)
        } else if (name === "shimmy") {
            // Anxiety's shiver: quick, small, many times
            const s = side()
            for (let i = 0; i < 6; i++) later(i * 85, () => { to("roll", i === 5 ? 0 : (i % 2 ? -1 : 1) * s * (8 - i) * r); to("handleTop", life.me.handles + (i % 2 ? 12 : -6)); to("handleBottom", life.me.handles + (i % 2 ? -6 : 12)) })
            later(540, () => { to("handleTop", life.me.handles); to("handleBottom", life.me.handles) })
            sound("shimmy", 0.7)
        } else if (name === "bounce") {
            // A hop on the rods: down, up, and back to where it hangs
            to("heave", -5.5 * r)
            later(280, () => to("heave", 4 * r))
            later(620, () => to("heave", 0))
            sound("servo-m", 0.6)
        } else if (name === "swing") {
            // Swings wide to one side and looks there, holds, and comes back
            const s = side()
            core.faceYaw = s * rnd(20, 32) * r
            to("yaw", core.faceYaw); to("roll", s * 12 * r); to("eyeX", s); to("handleTop", me.handles + 14); to("handleBottom", me.handles + 14)
            later(rnd(700, 1000), () => { to("roll", 0); to("handleTop", life.me.handles); to("handleBottom", life.me.handles) })
            sound("servo-l", 0.7)
        } else if (name === "spin") {
            core.faceYaw += side() * 360
            to("yaw", core.faceYaw); to("lidTop", -0.2); to("lidBottom", -0.2); to("handleTop", me.handles + 22); to("handleBottom", me.handles + 22)
            later(1100, () => core.rest())
            sound("spin", 0.9)
        } else if (name === "lookUp") {
            to("pitch", 26 * r); to("eyeY", 1); to("handleTop", me.handles + 20); to("pupil", 1.3)
            later(rnd(800, 1500), () => { to("pitch", core.facePitch); to("eyeY", 0); to("handleTop", life.me.handles); to("pupil", 1) })
            sound("servo-m", 0.6)
        } else if (name === "lean") {
            // The lunge: forward and down at once, held a moment, then back
            to("thrust", 18 * r); to("pitch", core.facePitch - 10 * r); to("heave", -3 * r)
            later(rnd(420, 600), () => { to("thrust", 0); to("pitch", core.facePitch); to("heave", 0) })
            sound("servo-l", 0.8)
        } else if (name === "glare") {
            if (core.follows) face(0.8)
            to("lidTop", 0.62); to("lidBottom", 0.5); to("brow", me.brow + 8); to("pupil", 0.7)
            later(rnd(900, 1400), () => core.rest())
            sound("servo-s", 0.4)
        } else if (name === "snort") {
            // Puffs up: the handles and the body go up together and settle
            to("heave", 2.5 * r); to("handleTop", me.handles + 16); to("handleBottom", me.handles + 16)
            later(rnd(380, 520), () => { to("heave", 0); to("handleTop", life.me.handles); to("handleBottom", life.me.handles) })
            sound("twitch", 0.6)
        } else if (name === "dart") {
            const s = side()
            to("eyeX", s); later(130, () => to("eyeX", -s)); later(270, () => to("eyeX", s * 0.6)); later(430, () => to("eyeX", 0))
            to("yaw", core.faceYaw + s * 9 * r); later(270, () => to("yaw", core.faceYaw - s * 7 * r)); later(520, () => to("yaw", core.faceYaw))
            sound("twitch", 0.45)
        } else if (name === "flinch") {
            to("pitch", core.facePitch + 13 * r); to("heave", 5 * r); to("lidTop", -0.25); to("lidBottom", -0.25); to("pupil", 0.6)
            to("handleTop", me.handles - 16); to("handleBottom", me.handles - 16)
            later(rnd(450, 700), () => core.rest())
            sound("twitch", 0.8)
        } else if (name === "widen") {
            to("lidTop", -0.25); to("lidBottom", -0.25); to("pupil", 1.45)
            later(rnd(600, 900), () => core.rest())
            sound("servo-s", 0.3)
        } else if (name === "squint") {
            to("lidTop", 0.66); to("lidBottom", 0.6); to("pupil", 0.8)
            later(rnd(700, 1100), () => core.rest())
            sound("servo-s", 0.3)
        } else if (name === "peer") {
            if (core.follows) face(1.15)
            else { core.faceYaw = side() * rnd(16, 30) * r; to("yaw", core.faceYaw); to("eyeX", Math.sign(core.faceYaw)) }
            to("roll", side() * rnd(7, 13) * r); to("pupil", 1.5); to("heave", -3 * r); to("lidTop", -0.15)
            later(rnd(900, 1500), () => { to("roll", 0); to("pupil", 1); to("heave", 0); to("lidTop", life.me.lids) })
            sound("servo-m", 0.55)
        } else if (name === "swagger") {
            core.faceYaw = side() * rnd(18, 28) * r
            to("yaw", core.faceYaw); to("roll", -Math.sign(core.faceYaw) * 6); to("pitch", 8); core.facePitch = 8
            later(1300, () => to("roll", 0))
            sound("servo-l", 0.6)
        } else if (name === "puff") {
            to("handleTop", me.handles + 26); to("handleBottom", me.handles + 26); to("pitch", core.facePitch + 9 * r); to("heave", 2.5)
            later(rnd(600, 900), () => core.rest())
            sound("servo-m", 0.6)
        }
        // `hold` is to keep still
        // Looking out of the screen, it comes back to that once a move that turned it away
        // has had its moment
        if (core.front && (core.faceYaw % 360 !== 0 || core.facePitch !== 0 || name === "glance")) {
            const n = ++life.turns
            later(1100, () => { if (n === life.turns) core.home() })
        }
    }

    readonly property Timer beat: Timer {
        running: life.core.seen && !life.core.still && life.core.down > 0.9
        interval: 600
        repeat: true
        onTriggered: {
            const me = life.me, speaking = life.core.speaking
            const span = speaking ? me.talk : me.beat
            interval = life.rnd(span[0], span[1])
            if (Math.random() < me.blink * (speaking ? 0.6 : 1)) life.blink()
            life.act(life.pick(speaking ? me.speaking : me.idle, "glance"))
        }
    }
}
