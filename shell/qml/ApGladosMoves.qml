// What GLaDOS does by herself (ApGlados): between the turns to where she looks she makes moves of
// her own, picked by what she does (`mode`), each a few goals for the springs of her parts
// (ApGlados.to) and what follows on them a moment later.
import QtQuick

ApLife {
    id: life

    /// The figure (ApGlados)
    required property Item her
    talk: ({ least: 0.09, most: 0.2, pause: 0.22, low: 0.35 })

    function to(part, value) { life.her.to(part, value) }
    function sound(kind, size) { life.her.sound(kind, size) }
    /// Her eye as she holds it when she does nothing
    function lids() { to("lidTop", life.her.lids); to("lidBottom", life.her.lids) }

    function blink() {
        to("lidTop", 1); to("lidBottom", 1)
        later(150, lids)
        sound("shutter", 0.4)
    }
    /// One move of hers
    function act(name) {
        if (name === "regard") {
            // She turns her face to who sits there, and looks
            to("face", 1); to("eyeUp", 1); to("inner", 0.5); to("lidTop", -0.4); to("lidBottom", -0.4)
            later(rnd(1500, 2600), () => { to("face", 0); to("eyeUp", 0); to("inner", 0); lids() })
            sound("arm-m", 0.6)
        } else if (name === "narrow") {
            // The flaps close on the eye and the eye sinks in its disc
            to("lidTop", 0.62); to("lidBottom", 0.55); to("inner", -0.25); to("eyeUp", -0.25)
            later(rnd(1000, 1900), () => { lids(); to("inner", 0); to("eyeUp", 0) })
            sound("shutter", 0.5)
        } else if (name === "tilt") {
            to("tilt", side() * rnd(0.6, 1))
            later(rnd(1200, 2200), () => to("tilt", 0))
            sound("arm-s", 0.4)
        } else if (name === "scan") {
            const s = side()
            to("eyeSide", s); to("twist", s * 0.5)
            later(520, () => { to("eyeSide", -s); to("twist", -s * 0.4) })
            later(1150, () => { to("eyeSide", 0); to("twist", 0) })
            sound("arm-s", 0.5)
        } else if (name === "rise") {
            // She draws herself up
            to("rear", 1); to("shell", -0.7); to("eyeUp", 1)
            later(rnd(1300, 2000), () => { to("rear", 0); to("shell", 0); to("eyeUp", 0) })
            sound("arm-l", 0.8)
        } else if (name === "leanIn") {
            to("lean", 1); to("inner", 0.7); to("eyeUp", 0.8); to("lidTop", -0.3); to("lidBottom", -0.3)
            later(rnd(1300, 2100), () => { to("lean", 0); to("inner", 0); to("eyeUp", 0); lids() })
            sound("arm-l", 0.7)
        } else if (name === "shift") {
            // From one side to the other, as something heavy does that hangs
            const s = side()
            to("twist", s); to("tilt", -s * 0.35)
            later(rnd(1500, 2300), () => { to("twist", 0); to("tilt", 0) })
            sound("arm-m", 0.5)
        } else if (name === "stress") {
            // A word that counts: the disc with her eye dips and the eye ducks in it, wide
            to("inner", -0.8); to("eyeUp", -0.3); to("lidTop", -0.5); to("lidBottom", -0.5)
            later(170, () => { to("inner", 0.3); to("eyeUp", 0.25) })
            later(420, () => { to("inner", 0); to("eyeUp", 0); lids() })
            sound("arm-s", 0.45)
        } else if (name === "dismiss") {
            // She has heard enough of that
            // She turns away, and her eye looks aside and down
            const s = -1
            to("twist", s); to("shell", 0.8); to("eyeSide", s * 0.8); to("eyeUp", -0.3); to("lidTop", 0.75); to("lidBottom", 0.7)
            later(rnd(900, 1400), () => { to("twist", 0); to("shell", 0); to("eyeSide", 0); to("eyeUp", 0); lids() })
            sound("arm-m", 0.6)
        } else if (name === "startle") {
            to("rear", 0.7); to("lidTop", -0.5); to("lidBottom", -0.5); to("eyeUp", 0.7)
            later(700, () => { to("rear", 0); lids(); to("eyeUp", 0) })
            sound("arm-m", 0.7)
        }
        // `hold` is to keep still
    }
    readonly property var moves: ({
        idle: { regard: 3, narrow: 2, tilt: 2, scan: 2.5, rise: 1, leanIn: 1.5, shift: 2, hold: 3 },
        thinking: { scan: 4, narrow: 2, tilt: 1, shift: 1, hold: 1 },
        speaking: { stress: 4, regard: 2, tilt: 1.5, leanIn: 1.5, narrow: 1.2, rise: 0.8, shift: 0.8, hold: 0.6 },
        listening: { narrow: 2, tilt: 2, dismiss: 1.2, scan: 1, hold: 3 }
    })
    readonly property Timer beat: Timer {
        running: life.her.seen && !life.her.still && life.her.down && life.her.drawn < 0.05
        interval: 1400
        repeat: true
        onTriggered: {
            const mode = life.her.mode
            interval = mode === "speaking" ? life.rnd(900, 2000) : mode === "thinking" ? life.rnd(1100, 2200) : life.rnd(2400, 5200)
            if (Math.random() < (mode === "speaking" ? 0.25 : 0.4)) life.blink()
            life.act(life.pick(life.moves[mode] || life.moves.idle, "hold"))
        }
    }
    // She begins a line with a look at who she says it to, and looks up when one of the staff
    // starts to talk
    readonly property Connections heard: Connections {
        target: life.her
        function onModeChanged() {
            if (life.her.still || !life.her.seen) return
            if (life.her.mode === "speaking") { life.act("regard"); life.beat.interval = 1300; if (life.beat.running) life.beat.restart() }
            else if (life.her.mode === "listening") { life.act("startle"); life.beat.interval = 1800; if (life.beat.running) life.beat.restart() }
        }
    }
}
