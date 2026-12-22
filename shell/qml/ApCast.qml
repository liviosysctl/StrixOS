pragma Singleton
// The cast of Aperture: how each of the staff carries itself. ApCore3D reads it and moves the
// figure accordingly, so one sees who hangs there from how it behaves, as one hears it from the
// voice (packages/say) and reads it from the eye (ApEye).
//
// For every one:
//   eye       which eye it has (ApEye)
//   lids      how far its lids are shut at rest, 0 open to 1 shut; brow: how its upper lid is
//             slanted, in degrees; handles: where it holds its two handles, in degrees
//   beat      between which times, in milliseconds, it does something while idle; talk: the
//             same while it speaks
//   blink     how likely a blink is with every beat
//   reach     how far its moves go (1 is plain), snap: how quickly (1 is plain), damp: how
//             cleanly a move stops (1 stops dead, less swings past and back; below 0.7 it
//             wobbles, which only Anxiety may)
//   tremble   how much it shakes all the time, in degrees: Anxiety alone; the others move in
//             deliberate moves with a clear start and stop and keep still in between
//   watch     how likely it looks to where the pointer is, when it does something
//   idle      what it does while idle, each with a weight; speaking: the same while it speaks.
//             The moves are those of ApCore3D.act
//   line      one sentence on its character, for whoever writes its lines (the director)
//
// `says` is what one of them says about something the sheet notices by itself (a full disk, an
// open incident), in its own words: the facts are the sheet's, the sentences are the character's.
import QtQuick
import Quickshell

Singleton {
    readonly property var plain: ({
        eye: "disc", lids: 0.12, brow: 0, handles: 0, beat: [1100, 2400], talk: [420, 900], blink: 0.35,
        reach: 1, snap: 1, damp: 0.9, tremble: 0, watch: 0.4,
        idle: { glance: 3, tilt: 2, nod: 1, flap: 1 },
        speaking: { nod: 3, tilt: 2, flap: 2, glance: 1 },
        line: ""
    })
    readonly property var cast: ({
        // Talks without a stop and never sits still: looks everywhere, fidgets with its handles,
        // waves them while it explains, nods at its own words, and startles easily
        wheatley: {
            eye: "ring", lids: 0.08, handles: 4, beat: [600, 1400], talk: [450, 900], blink: 0.5, reach: 1.1, snap: 1.05, damp: 0.85, watch: 0.6,
            idle: { glance: 5, tilt: 3, fidget: 4, flap: 2, nod: 1, widen: 1, peer: 2, hold: 1 },
            speaking: { nod: 4, flap: 4, fidget: 3, tilt: 3, glance: 3, widen: 2, lean: 1 },
            line: "Friendly, rambling and unsure of himself: opens with oh, okay or alright, speaks in contractions, corrects himself, trails off, reassures you, and is proud of small things. Four or five words a sentence, hardly ever a digit."
        },
        // Fears the worst: wide eye, handles drawn in, shakes, its look darts about, flinches
        anxiety: {
            eye: "segments", lids: 0, handles: -10, beat: [380, 900], talk: [220, 520], blink: 0.65, reach: 0.7, snap: 1.6, damp: 0.55, tremble: 0.9, watch: 0.3,
            idle: { dart: 5, glance: 3, flinch: 2, widen: 2, flap: 1 },
            speaking: { dart: 4, flinch: 3, nod: 2, widen: 2, shimmy: 2 },
            line: "Worried and in a hurry: counts the minutes, repeats the deadline, asks you please not to be late."
        },
        // Furious: the lid low and slanted, a narrow eye, it glares and lunges forward at every
        // word that matters, hard and short, and holds still between
        anger: {
            eye: "rays", lids: 0.42, brow: 16, handles: 14, beat: [900, 1700], talk: [550, 1000], blink: 0.12, reach: 1.3, snap: 1.25, damp: 0.85, watch: 0.8,
            idle: { glare: 4, lean: 3, snort: 3, flap: 1, hold: 2 },
            speaking: { lean: 6, snort: 3, shake: 2, glare: 2, flap: 2 },
            line: "Furious and curt: two or three words a sentence, orders, no pleasantries."
        },
        // Earnest and by the book: upright, slow, level; one deliberate nod, a steady look
        morality: {
            eye: "rings", lids: 0.18, handles: 0, beat: [2200, 4200], talk: [900, 1700], blink: 0.3, reach: 0.6, snap: 0.5, damp: 1, watch: 0.9,
            idle: { bow: 2, tilt: 1, glance: 1, hold: 3 },
            speaking: { bow: 4, hold: 2, tilt: 1, shake: 1 },
            line: "Earnest, formal and careful: says what the rule is, asks for your yes, does nothing without it."
        },
        // Wants to know everything: follows the pointer, cocks its head, opens its lens wide
        curiosity: {
            eye: "lens", lids: 0.02, handles: 8, beat: [700, 1400], talk: [450, 850], blink: 0.4, reach: 1.15, snap: 1.05, damp: 0.9, watch: 0.95,
            idle: { peer: 6, tilt: 4, widen: 3, glance: 2, flap: 1 },
            speaking: { tilt: 5, peer: 4, widen: 3, nod: 1, flap: 2 },
            line: "Childlike and delighted: mostly short questions that open with oh, ooh or hey, each about the next thing it sees; never explains."
        },
        // Over the moon about one thing: restless in large moves, hops on its rods, swings wide,
        // spins on its axis, looks up, cannot wait; quick, but every move is whole
        space: {
            eye: "dial", lids: 0.04, handles: 12, beat: [520, 1000], talk: [450, 800], blink: 0.3, reach: 1.4, snap: 1.2, damp: 0.8, watch: 0.15,
            idle: { lookUp: 4, spin: 2, swing: 4, bounce: 3, glance: 3, flap: 2 },
            speaking: { bounce: 4, swing: 4, lookUp: 3, spin: 2, flap: 3, nod: 1 },
            line: "Manic and single-minded: bursts of two to five words, repeats a word at once, says space in most lines and hardly ever you; everything is about room and how much is left."
        },
        // Sure of itself: narrow eye, chin up, broad slow turns, a punch of the handles
        adventure: {
            eye: "bar", lids: 0.36, brow: -6, handles: 18, beat: [1100, 2300], talk: [550, 1000], blink: 0.2, reach: 1.2, snap: 0.9, damp: 0.9, watch: 0.5,
            idle: { swagger: 4, puff: 3, tilt: 2, glance: 2, squint: 2 },
            speaking: { puff: 4, nod: 3, swagger: 3, lean: 2, flap: 3 },
            line: "A swaggering action hero: boasts in contractions, talks to you directly, never says partner, treats every outage as a fight he will win."
        }
    })

    /// What the staff says by itself, each in a few ways; %name is a fact that is put in
    readonly property var lines: ({
        space: {
            disk: [
                "Space! No space! This disk. %percent percent. So full. Need space!",
                "%percent percent! %percent percent! This disk. Want space. Big space!",
                "Hey. Hey. Out of space! This disk. %percent percent. Make space. Space!"
            ]
        },
        anger: {
            incident: [
                "%title! %key! Nobody moved. Fix it. Now!",
                "%key! %title! Still! Fix it!",
                "%title! Still broken! %key. Fix it. Now!"
            ]
        }
    })
    /// The line of `who` about `what` with these facts; `pick` chooses the way of saying it, so
    /// the same thing always reads the same. Without a line of its own: `plain`
    function says(who, what, facts, pick, plain) {
        const ways = (lines[who] || {})[what]
        if (!ways) return plain
        let line = ways[Math.abs(Math.round(Number(pick) || 0)) % ways.length]
        for (const k in facts) line = line.split("%" + k).join(String(facts[k]))
        // A fact that is missing leaves no hole: "! ." and the like close up
        return line.replace(/\s+([!.,])/g, "$1").replace(/([!.])\s*[!.]+/g, "$1").trim()
    }

    /// How `who` carries itself: its own entries over the plain ones
    function of(who) {
        const own = cast[who] || {}
        const all = {}
        for (const k in plain) all[k] = own[k] === undefined ? plain[k] : own[k]
        return all
    }
}
