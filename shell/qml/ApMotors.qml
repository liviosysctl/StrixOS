pragma Singleton
// The motors of Aperture's figures, as one hears them. A figure only says that it moved
// (`moved(kind, size)` of ApGlados and ApCore3D); whoever shows the figure passes that on to
// `moved` here, and this decides whether the move is heard at all, as what and how loud. So
// there is one place that keeps the figures discreet.
//
// While anyone speaks, the voice is what one hears. Then only the large moves of a figure are
// heard at all, seldom, and far below the voice: of GLaDOS a whole heave of her body (arm-l), of
// a core a large turn; never a glance, a lid or a blink. Between lines a figure is heard a little
// more, still spaced out: every kind of move rests a while before it sounds again, and so does
// the figure as a whole, the small moves longest. Small moves of GLaDOS (her head, the plates of
// her eye) are heard only when nothing else of hers was heard for a while.
//
// What is heard goes to the stage as `ApStage.motor(name, level)`: the name of a motor of
// packages/sounds (motion.rs) and how loud it is, 1 being as loud as it was made. Sounds plays
// it; the rig writes it down for the sound track of a film. The levels are set against the
// voices: a motor at 1 lies some 14 dB (GLaDOS) and 18 dB (a core) below a spoken line, one at
// `under` some 24 dB below it.
//   ApMotors.moved("glados", "arm-m", 0.6, true)
import QtQuick
import Quickshell

Singleton {
    id: motors

    /// When a motor of each figure was last heard, in ms: { who: { kind: ms, any: ms } }
    property var heard: ({})

    /// How loud a move is heard while a voice speaks: a fifth, 14 dB below its own level
    readonly property real under: 0.2

    /// For each move: how large it must be to be heard at all, whether it is heard while a voice
    /// speaks, how long the same move rests and how long the figure rests after it (ms), and how
    /// loud it is between lines
    readonly property var rules: ({
        // GLaDOS: her body heaves (arm-l, arm-m), her head turns (arm-s), the plates over her
        // eye slide (shutter), her pointer presses (click)
        "arm-l": { least: 0.3, voiced: true, same: 5000, rest: 3000, level: 1 },
        "arm-m": { least: 0.3, voiced: false, same: 4000, rest: 3000, level: 0.85 },
        "arm-s": { least: 0.45, voiced: false, same: 8000, rest: 5000, level: 0.7 },
        "shutter": { least: 0.45, voiced: false, same: 10000, rest: 5000, level: 0.7 },
        "click": { least: 0, voiced: true, same: 150, rest: 0, level: 1 },
        // A core: small and light, its servos short
        "servo-l": { least: 0.5, voiced: true, same: 3000, rest: 1800, level: 1 },
        "spin": { least: 0.5, voiced: true, same: 4000, rest: 1800, level: 1 },
        "shimmy": { least: 0.5, voiced: true, same: 4000, rest: 1800, level: 1 },
        "servo-m": { least: 0.5, voiced: true, same: 3000, rest: 1800, level: 0.9 },
        "twitch": { least: 0.5, voiced: false, same: 3000, rest: 2500, level: 0.9 },
        "nod": { least: 0.4, voiced: false, same: 3000, rest: 2500, level: 0.9 },
        "servo-s": { least: 0.35, voiced: false, same: 4000, rest: 3000, level: 0.8 },
        "blink": { least: 0, voiced: false, same: 3000, rest: 0, level: 1 },
        // A turret opens its wings to speak and shuts them after
        "wings-open": { least: 0.3, voiced: true, same: 1000, rest: 0, level: 0.9 },
        "wings-shut": { least: 0.3, voiced: true, same: 1000, rest: 0, level: 0.9 }
    })

    /// While a voice speaks, a figure is heard at most once in this many ms
    readonly property int voicedRest: 7000
    /// Between lines, no two moves of any figures are heard closer than this many ms (a blink
    /// aside): with GLaDOS and a few cores on the sheet, they take turns
    readonly property int apart: 700
    /// When any move of any figure was last heard, in ms
    property real last: 0

    /// A figure moved. `who` is glados or one of the staff, `kind` the move (blink, servo-s,
    /// servo-m, servo-l, nod, shimmy, twitch and spin of a core; arm-s, arm-m, arm-l, shutter and
    /// click of GLaDOS), `size` how large it was, 0 to 1, and `speaking` whether the figure
    /// itself speaks
    function moved(who, kind, size, speaking) {
        const rule = motors.rules[kind]
        if (!rule || size < rule.least) return
        // Any voice on the stage counts, not only the figure's own
        const voiced = speaking || ApStage.speaking
        if (voiced && !rule.voiced) return
        const now = Date.now()
        const mine = motors.heard[who] || (motors.heard[who] = {})
        if (now - (mine[kind] || 0) < rule.same) return
        // The blink is not a move of the body: it neither waits for one nor holds one back
        const body = kind !== "blink"
        if (body && now - (mine.any || 0) < (voiced ? motors.voicedRest : rule.rest)) return
        if (body && now - motors.last < motors.apart) return
        mine[kind] = now
        if (body) { mine.any = now; motors.last = now }
        // Larger moves are heard a little louder, from 70 % for the least to 100 %
        const level = rule.level * (0.7 + 0.3 * Math.min(1, size)) * (voiced ? motors.under : 1)
        ApStage.motor(kind, level)
    }
}
