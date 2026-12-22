// The time of a figure that moves by itself (ApGladosMoves, ApCoreMoves): what is still to come of
// its moves (`later`, run by `pass` as its frames go by), the flicker of its voice where nobody
// says how loud that is (`voice`), and a choice among moves by their weights (`pick`). It stands
// still whenever the figure does, and with nothing to come a frame costs it an addition.
import QtQuick

QtObject {
    id: life

    /// In seconds, as far as the figure has lived
    property real clock: 0
    /// What is still to come: [{ at, run }], in seconds of `clock`, and when the first of it is due
    readonly property var todo: []
    property real due: Infinity
    function later(ms, run) {
        const at = life.clock + ms / 1000
        life.todo.push({ at: at, run: run })
        if (at < life.due) life.due = at
    }
    /// Time goes on: runs what is due, in the order it was asked for
    function pass(dt) {
        life.clock += dt
        if (life.due > life.clock) return
        const now = [], todo = life.todo
        for (let i = 0; i < todo.length;) { if (todo[i].at <= life.clock) now.push(todo.splice(i, 1)[0]); else i++ }
        for (const t of now) t.run()
        life.due = Infinity
        for (const t of todo) if (t.at < life.due) life.due = t.at
    }

    /// How someone talks: between how many seconds a syllable lasts, how likely it is a pause,
    /// and how loud the least of the others is
    property var talk: ({ least: 0.07, most: 0.16, pause: 0.2, low: 0.35 })
    property real voiced: 0
    property real quiet: 0
    /// How loud the voice is: as loud as it is said to be (`level`), else the flicker of someone
    /// talking
    function voice(dt, level) {
        if (level >= 0) return level
        life.quiet -= dt
        if (life.quiet <= 0) {
            life.quiet = rnd(life.talk.least, life.talk.most)
            life.voiced = Math.random() < life.talk.pause ? 0.1 : rnd(life.talk.low, 1)
        }
        return life.voiced
    }

    function rnd(a, b) { return a + Math.random() * (b - a) }
    function side() { return Math.random() < 0.5 ? -1 : 1 }
    /// One of the moves, by its weight
    function pick(moves, otherwise) {
        let sum = 0
        for (const k in moves) sum += moves[k]
        let at = Math.random() * sum
        for (const k in moves) { at -= moves[k]; if (at <= 0) return k }
        return otherwise
    }
}
