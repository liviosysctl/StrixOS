# What makes a voice that of a machine (packages/say): the last step before the level and the hall. The
# speech model speaks in the voice of a reference, but like a human: it takes over the timbre and the
# loudspeaker, not what the games do to the pitch. Measured in Portal 1 and 2, 24 lines each, where
# "held" is how much of a voice stays within 0.15 semitones for 50 ms, and "steps" how firmly it
# sits on semitones (0 not at all, 1 always):
#
#                                      held   steps
#   Cave Johnson, a human              0.08   0.05
#   GLaDOS, in both games              0.46   0.53
#   turrets                            0.49   0.56
#   Curiosity                          0.50   0.53
#   Space, Adventure, Fact             0.25   0.36
#   Wheatley (nothing is done to him)  0.09   0.04
#   the speech model, every voice      0.12   0.08
#
# So the first thing done here is the games' own: a syllable is one note, on a semitone, and the next
# one begins with a step (melody.py). The rest is small, and different for each core, so they are told
# apart: the body the loudspeaker sits in (a short ringing of its size), a tremble of the current, a
# second voice close behind the first, and what the loudspeaker lacked against the game.
#
# How strong it is: SOUNDS holds each voice at `medium`, MIDDLE is what a voice gets that nobody asked about.
# To change it without building anything, write a line for a voice into
# ~/.local/share/<id>/voices/machine, "wheatley light", with off, light, medium or strong; "all" is every
# voice that has none of its own. The next line that is read has it.
#
# What it costs: a tenth of a second for each line, and one more of 100 words that a recogniser
# mishears at medium (3.8 instead of 2.7; 3.2 at light, 5.4 at strong).
import os

import numpy as np

MIDDLE = "medium"
# How much of each of it: how firmly the pitch sits, how long a note is held, how far the melody still swings,
# and the rest of it
STRENGTHS = {
    "light": dict(snap=0.7, hold=0.5, widen=1.0, rest=0.5),
    "medium": dict(snap=1.0, hold=1.0, widen=1.0, rest=1.0),
    "strong": dict(snap=1.2, hold=3.0, widen=0.8, rest=1.7),
}

# snap: how firmly the pitch sits on its note, up to 1. hold: what a new note costs (melody.notes).
# body: the length of the ringing in ms and how much comes back each time. tremble: how often in Hz, and
# how deep. second: how far behind in ms, and how loud. speaker: bands lifted or cut, (Hz, octaves, dB),
# and `thin`, below which there is nothing. GLaDOS is not here: her model was trained on what the game did
SOUNDS = {
    # Lively: his notes change fast and a quarter of his own glide stays
    "wheatley": dict(snap=0.75, hold=6, body=(1.9, 0.32), thin=160, speaker=[(2100, 1.5, 3)]),
    # A defective turret: the current trembles
    "anxiety": dict(snap=0.75, hold=4, body=(1.5, 0.3), tremble=(38, 0.18), speaker=[(1100, 1, 3)]),
    # Big and rough
    "anger": dict(snap=0.85, hold=10, body=(4.3, 0.35), tremble=(52, 0.3), speaker=[(2600, 1.2, 3)]),
    # Correct, and two of him
    "morality": dict(snap=0.85, hold=10, body=(3.1, 0.22), second=(13, 0.35), speaker=[(2800, 1, 2)]),
    # Tiny
    "curiosity": dict(snap=0.95, hold=14, body=(1.3, 0.25), speaker=[(1600, 1, 3)]),
    "space": dict(snap=0.9, hold=12, body=(2.3, 0.28), speaker=[(1900, 1.6, 5)]),
    "adventure": dict(snap=0.85, hold=10, body=(2.8, 0.3), thin=140, speaker=[(1400, 1.5, 3)]),
    # As the turrets of the game: the pitch, and nothing else
    "turrets": dict(snap=0.8, hold=4),
}


def strength(name, folder):
    """What the file says for this voice, else for all, else MIDDLE"""
    said = {}
    try:
        with open(os.path.join(folder, "machine"), encoding="utf-8") as f:
            said = dict(line.split()[:2] for line in f if len(line.split()) >= 2)
    except OSError:
        pass
    asked = said.get(name, said.get("all", MIDDLE))
    return asked if asked in STRENGTHS or asked == "off" else MIDDLE


def bend(name, much):
    """What melody.py is to do with the pitch: (widen, snap, hold), None when nothing"""
    if name not in SOUNDS or much not in STRENGTHS:
        return None
    how, by = SOUNDS[name], STRENGTHS[much]
    return by["widen"], min(1.0, how["snap"] * by["snap"]), how["hold"] * by["hold"]


def body(a, rate, name, much):
    """The rest of it"""
    if name not in SOUNDS or much not in STRENGTHS:
        return a
    how, by = SOUNDS[name], STRENGTHS[much]["rest"]
    t = np.arange(len(a)) / rate
    if "tremble" in how:
        often, deep = how["tremble"]
        deep = min(0.6, deep * by)
        a = a * (1 - deep / 2 + deep / 2 * np.cos(2 * np.pi * often * t))
    if "second" in how:
        behind, loud = how["second"]
        # It wanders a little, as two that speak together do
        a = a + min(0.7, loud * by) * np.interp(t - behind / 1000 - 0.0012 * np.sin(2 * np.pi * 0.7 * t), t, a, left=0)
    size = 1 << (len(a) + rate // 10 - 1).bit_length()
    f = np.fft.rfftfreq(size, 1 / rate)
    answer = np.ones(len(f), complex)
    if "body" in how:
        long, back = how["body"]
        # What comes back is duller each time: a housing is no spring
        back = min(0.55, back * by) / np.sqrt(1 + (f / 5000) ** 2)
        answer /= 1 - back * np.exp(-2j * np.pi * f * long / 1000)
    for middle, wide, gain in how.get("speaker", ()):
        answer *= 10 ** (gain * by / 20 * np.exp(-0.5 * (np.log2(np.maximum(f, 1) / middle) / (wide / 2)) ** 2))
    if "thin" in how:
        answer *= 1 / np.sqrt(1 + (how["thin"] / np.maximum(f, 1)) ** 6)
    return np.fft.irfft(np.fft.rfft(a, size) * answer, size)[: len(a)]
