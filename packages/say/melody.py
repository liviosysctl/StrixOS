"""The melody of a spoken line, reshaped (packages/say).

    melody.py LINE.wav [--shift ST] [--widen K] [--snap S] [--waver ST]

A voice of the staff is a reader of Piper whose melody is changed until it moves the way that
character moves in the games: Wheatley swings twice as far as a reader does, a turret sits on
semitones as a machine sings, a nervous core trembles. This program hears the line, follows its
pitch, and prints what has to be added to it: a pitch map for rubberband, one line per 10 ms
with a sample frame and semitones.

    --widen 1.5   every rise and fall half as large again around the middle of the voice
    --snap 0.9    the pitch is pulled onto the nearest semitone (1: all the way)
    --waver 0.35  the pitch trembles by so many semitones
    --shift 4     the whole line is raised by so many semitones (rubberband --pitch does that;
                  here it only says which semitones the snapped line lands on)
"""

import sys
import wave

import numpy as np

# What rubberband gives out is this much older than what it reads when it changes the pitch
# (measured at 22050 Hz with both of its engines: 70 to 80 ms), so every entry stands later.
LATE = 0.075


def load(path):
    with wave.open(path, "rb") as w:
        count, rate, channels, width = w.getnframes(), w.getframerate(), w.getnchannels(), w.getsampwidth()
        raw = w.readframes(count)
    a = np.frombuffer(raw, dtype={1: np.uint8, 2: np.int16, 4: np.int32}[width]).astype(np.float64)
    a = (a - 128) / 128 if width == 1 else a / float(2 ** (8 * width - 1))
    if channels > 1:
        a = a.reshape(-1, channels).mean(axis=1)
    return a, rate


def track(a, rate, low=60.0, high=600.0):
    """The pitch every 10 ms in Hz, 0 where nobody speaks or the sound has no pitch"""
    window, hop = int(rate * 0.045), int(rate * 0.01)
    near, far = int(rate / high), int(rate / low)
    loudest = np.max(np.abs(a)) or 1.0
    frames = []
    for start in range(0, len(a) - window, hop):
        x = a[start : start + window]
        if np.sqrt(np.mean(x * x)) < 0.03 * loudest:
            frames.append(None)
            continue
        x = x - x.mean()
        spectrum = np.fft.rfft(x * np.hanning(window), 2 * window)
        r = np.fft.irfft(np.abs(spectrum) ** 2)[: far + 1]
        frames.append(r / r[0] if r[0] > 0 else None)
    # First the middle of the voice, from the frames that are clearly voiced ...
    first = []
    for r in frames:
        if r is None:
            continue
        k = near + int(np.argmax(r[near : far + 1]))
        if r[k] > 0.6:
            first.append(rate / k)
    out = np.zeros(len(frames))
    if len(first) < 5:
        return out
    middle = float(np.median(first))
    # ... then every frame within an octave of it, so that the pitch never jumps to half or double
    near, far = max(near, int(rate / (middle * 1.9))), min(far, int(rate / (middle / 1.9)))
    for n, r in enumerate(frames):
        if r is None:
            continue
        k = near + int(np.argmax(r[near : far + 1]))
        if r[k] < 0.5:
            continue
        lag = float(k)
        if 0 < k < len(r) - 1:
            before, here, after = r[k - 1], r[k], r[k + 1]
            bend = before - 2 * here + after
            if bend != 0:
                lag = k + 0.5 * (before - after) / bend
        out[n] = rate / lag
    return out


def notes(land, voiced, hold):
    """The semitone each frame is sung on: the row of notes that lies nearest to the pitch, where every
    change of note costs `hold`. So a syllable is one note, held to its end, and the next begins with a
    step: this is what the games do to the voices of their machines"""
    low = int(np.floor(land[voiced].min())) - 1
    rows = np.arange(low, int(np.ceil(land[voiced].max())) + 2)
    cost, back = np.zeros(len(rows)), np.zeros((len(land), len(rows)), int)
    for i in np.flatnonzero(voiced):
        best = int(np.argmin(cost))
        change = cost[best] + (hold if voiced[i - 1] else 0.0)
        back[i] = np.where(cost <= change, np.arange(len(rows)), best)
        cost = np.minimum(cost, change) + (land[i] - rows) ** 2
    out, at = np.zeros(len(land)), int(np.argmin(cost))
    for i in np.flatnonzero(voiced)[::-1]:
        out[i] = rows[at]
        at = back[i][at]
    return out


def nearest(land, voiced):
    """The semitone next to each frame, and a new one only when the voice is well past the middle"""
    held, note = np.zeros(len(land)), None
    for i in range(len(land)):
        if not voiced[i]:
            note = None
            continue
        if note is None or abs(land[i] - note) > 0.62:
            note = round(land[i])
        held[i] = note
    return held


def melody(a, rate, shift=0.0, widen=1.0, snap=0.0, waver=0.0, limit=8.0, hold=0.0):
    """(sample frame, semitones to add) every 10 ms; empty when the line has no voice"""
    pitch = track(a, rate)
    hop, window = int(rate * 0.01), int(rate * 0.045)
    voiced = pitch > 0
    if voiced.sum() < 5:
        return []
    middle = np.median(pitch[voiced])
    tone = np.zeros(len(pitch))
    tone[voiced] = 12 * np.log2(pitch[voiced] / middle)
    # A single frame that jumps away from both neighbours is an error of the ear, not melody
    for i in range(1, len(tone) - 1):
        if voiced[i - 1] and voiced[i] and voiced[i + 1] and abs(tone[i] - tone[i - 1]) > 4 and abs(tone[i] - tone[i + 1]) > 4:
            tone[i] = (tone[i - 1] + tone[i + 1]) / 2
    add = np.clip((widen - 1) * tone, -limit, limit)
    if snap > 0:
        # Where the line lands, in semitones from A 440, and the note it is held on
        land = 12 * np.log2(middle / 440.0) + shift + tone + add
        held = notes(land, voiced, hold) if hold else nearest(land, voiced)
        add = np.where(voiced, add + snap * (held - land), add)
    # Between two voiced stretches the shift glides from one to the next
    index = np.arange(len(pitch))
    add = np.interp(index, index[voiced], add[voiced])
    span = 3 if snap > 0 else 7
    add = np.convolve(np.pad(add, span // 2, mode="edge"), np.ones(span) / span, mode="valid")
    if waver > 0:
        # 6.5 times a second, and not quite evenly
        t = index * 0.01
        add = add + waver * (np.sin(2 * np.pi * 6.5 * t) + 0.4 * np.sin(2 * np.pi * 9.7 * t + 1.0))
    return [(int(i * hop + window // 2 + LATE * rate), float(v)) for i, v in enumerate(add)]


def main(args):
    options = {"--shift": 0.0, "--widen": 1.0, "--snap": 0.0, "--waver": 0.0}
    path = None
    while args:
        arg = args.pop(0)
        if arg in options:
            options[arg] = float(args.pop(0))
        else:
            path = arg
    if path is None:
        print(__doc__, file=sys.stderr)
        return 64
    a, rate = load(path)
    for frame, semitones in melody(a, rate, options["--shift"], options["--widen"], options["--snap"], options["--waver"]):
        print(frame, f"{semitones:.3f}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
