# Who reads for whom (packages/say), and the reading itself: a line goes in, words already, and comes
# out in pieces, each sentence or few of them as sound. Three ways, the first that is there:
#
#   a reference   voices/NAME/ref.wav: the speech model reads in that voice (voice.py)
#   a model       voices/NAME.onnx: a model of Piper trained for that voice, as it is
#   a reader      one of the free readers StrixOS brings (READERS), its melody reshaped until it
#                 moves as that character does
#
# The cores and the turrets are made machines after that (machine.py); GLaDOS stays as her model is.
#
# Each reader is designed after how that character talks in the games, measured there (median pitch,
# how far the melody swings, how much of it sits on semitones, words a second, the filter of its
# loudspeaker) and here in the same way, three lines each.
import json
import os
import re
import shutil
import subprocess
import tempfile

import numpy as np

import machine
import melody
import sound
import voice

# The breath between two sentences of a trained model, in seconds, beside what it leaves itself
BREATH = 0.35
# The first piece of a long line for the speech model is short, so it begins soon; the others are as
# long as they may be: every piece begins anew in its tone
SOON, WHOLE = 2.5, 14
# The cores of Portal 2 share one loudspeaker: thin below, a peak around 2.8 kHz, a deep notch at
# 3.8 kHz and a second one near 8.5 kHz
CORE = "highpass 220 equalizer 2800 0.9q 5 equalizer 3800 5q -14 equalizer 8500 4q -10"

# reader and speaker: who reads. slow: how slowly (1 is the reader's own pace). pause: the silence
# between two sentences. shift: semitones up or down. widen: how far the melody swings. snap: how
# firmly the pitch sits on semitones. waver: how much it trembles. colour: what the loudspeaker does
READERS = {
    # game 182 Hz, swings 18.8 semitones, 3.0 words/s, no filter, the brightest of all.
    # here 160 Hz, 10 to 13 semitones, 3.0 words/s. A Londoner; no free reader is from Bristol
    "wheatley": dict(reader="british", speaker=81, slow=0.85, pause=0.15, shift=5, widen=2.1, colour="highpass 140 treble 3 3500"),
    # game 124 Hz reaching 383 Hz, swings 25 semitones, bursts of two words, a fifth is pause.
    # here 171 Hz, 15 semitones, 2.9 words/s
    "space": dict(reader="american", speaker=203, slow=0.95, pause=0.3, shift=2, widen=1.8, colour=CORE),
    # game 176 Hz, swings 24 semitones, 3.1 words/s, the most melodic. here 157 Hz, 14 semitones
    "adventure": dict(reader="american", speaker=204, slow=1.1, pause=0.25, shift=2, widen=1.6, colour=CORE),
    # game 328 Hz, 63 % on semitones, four words a question, dull above 2 kHz.
    # here 337 Hz, 45 % on semitones
    "curiosity": dict(reader="american", speaker=351, slow=1.3, pause=0.1, shift=4, widen=1.5, snap=1, colour="highpass 250 lowpass 3600"),
    # game 311 Hz, 59 % on semitones, 2.4 words/s, two or three words, a small loudspeaker.
    # here 309 Hz, 54 % on semitones, 2.9 words/s
    "turrets": dict(reader="american", speaker=396, slow=1.4, pause=0.3, shift=5, widen=1.1, snap=0.9, colour="highpass 300 lowpass 3400"),
    # game: the Anger sphere only growls. here a low voice with more below and a rough edge: 97 Hz.
    # Its head keeps its size and the roughness stays mild: with the head made larger a recogniser
    # took "fix it" for "exit" and "failed" for "field" in half of the lines
    "anger": dict(reader="american", speaker=248, slow=1.05, pause=0.3, shift=-3, widen=1.5, colour="bass 3 160 overdrive 5 20 highpass 90 lowpass 7000"),
    # game: the Morality core never speaks. here a part of GLaDOS as the others of Portal 1: a steady
    # voice, half on semitones, slow: 198 Hz, 3.1 words/s
    "morality": dict(reader="british", speaker=90, slow=1.35, pause=0.35, widen=0.75, snap=0.6, colour="highpass 180 lowpass 5200"),
    # not in the games. A hurried voice that trembles: 150 Hz, 4.5 words/s
    "anxiety": dict(reader="american", speaker=350, slow=1.12, pause=0.12, shift=2, widen=1.4, waver=0.35, colour="highpass 200 treble 2 3000"),
    # game 157 Hz, swings 9.5 semitones, 59 % on semitones, 2.6 words/s, dark.
    # here, until a voice of her own is imported: 171 Hz, 42 % on semitones
    "glados": dict(reader="american", speaker=20, slow=1.25, pause=0.3, shift=-5, widen=0.9, snap=0.9, colour="highpass 120 lowpass 5000"),
}


def sentences(text):
    """One after the other, each with its end"""
    return [s for s in re.split(r"(?<=[.!?])\s+", text) if re.search(r"\w", s)] or [text]


def pieces(text, seconds):
    """A line for the speech model in pieces: `seconds` says how long a text will be. Most lines stay whole"""
    if seconds(text) <= WHOLE:
        return [text]
    parts = []
    for part in sentences(text):
        # A sentence without an end is cut where it breathes
        parts += re.split(r"(?<=[,;:])\s+", part) if seconds(part) > WHOLE else [part]
    out = []
    for part in parts:
        if out and (seconds(out[-1]) < SOON or len(out) > 1 and seconds(out[-1] + " " + part) <= WHOLE):
            out[-1] += " " + part
        else:
            out.append(part)
    # Two words alone at the end sound lost
    if len(out) > 1 and seconds(out[-1]) < SOON:
        out[-2:] = [" ".join(out[-2:])]
    return out


# ---------------------------------------------------------------- Effects of sox
def coloured(a, rate, colour):
    """What the loudspeaker of the character does, one line of effects of sox"""
    if not colour:
        return a
    raw = ["-t", "f32", "-r", str(rate), "-c", "1", "-"]
    done = subprocess.run(["sox", *raw, *raw, "gain", "-6", *colour.split()], input=a.astype("<f4").tobytes(), capture_output=True)
    return np.frombuffer(done.stdout, "<f4") if done.returncode == 0 and done.stdout else a


WORK = []


def tidy():
    """The files of a line that is broken off"""
    for folder in WORK:
        shutil.rmtree(folder, ignore_errors=True)


def reshaped(a, rate, how):
    """The melody of a reader, changed until it is the character's (melody.py, rubberband)"""
    shift, widen, snap, waver, hold = (how.get(k, d) for k, d in (("shift", 0), ("widen", 1), ("snap", 0), ("waver", 0), ("hold", 0)))
    if (shift, widen, snap, waver) == (0, 1, 0, 0):
        return a
    with tempfile.TemporaryDirectory(prefix="say.", dir=os.environ.get("XDG_RUNTIME_DIR")) as folder:
        WORK.append(folder)
        line, tuned, bend = (os.path.join(folder, n) for n in ("line.wav", "tuned.wav", "melody"))
        sound.write(line, a, rate)
        args = ["rubberband", "-q", "--fine", "--formant", "--pitch", str(shift)]
        # A line without a voice in it has no melody to change
        if points := melody.melody(a, rate, shift, widen, snap, waver, hold=hold):
            with open(bend, "w") as f:
                f.writelines("%d %.3f\n" % p for p in points)
            args += ["--pitchmap", bend]
        done = subprocess.run([*args, line, tuned], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return sound.read(tuned)[0] if done.returncode == 0 else a


# ---------------------------------------------------------------- Reading
def piper(model):
    """A model of Piper, loaded in a quarter of the time: what onnxruntime thinks up to save memory
    takes it 0.6 s, and the line is as quick without"""
    import onnxruntime
    from piper import PiperVoice
    from piper.config import PiperConfig

    options = onnxruntime.SessionOptions()
    options.graph_optimization_level = onnxruntime.GraphOptimizationLevel.ORT_DISABLE_ALL
    options.enable_mem_reuse = False
    options.intra_op_num_threads = min(8, os.cpu_count() or 4)
    with open(model + ".json", encoding="utf-8") as f:
        config = PiperConfig.from_dict(json.load(f))
    return PiperVoice(config=config, session=onnxruntime.InferenceSession(model, options, providers=["CPUExecutionProvider"]))


class Reading:
    """A line in the voice of `name`. `parts` yields its pieces, (text, sound); from the first one on
    `rate` is the one of its sound, `pause` the silence between two of them, and `expects` says how
    many seconds a text that is still to be read will take"""

    def __init__(self, name, text):
        self.text = text
        self.folder = os.path.join(voice.DATA, name)
        own = self.folder + ".onnx"
        self.own = own if os.path.isfile(own) and os.path.isfile(own + ".json") else None
        self.how = READERS.get(name, READERS["glados"])
        self.cast = voice.there(self.folder)
        self.rate, self.pause = (voice.RATE, voice.PAUSE) if self.cast else (0, 0)
        self.name, self.much = name, machine.strength(name, voice.DATA)
        self.bend = machine.bend(name, self.much)

    def parts(self):
        done = 0
        if self.cast:
            colour = ""
            if os.path.isfile(os.path.join(self.folder, "sox")):
                with open(os.path.join(self.folder, "sox"), encoding="utf-8") as f:
                    colour = f.readline().strip()
            with open(os.path.join(self.folder, "ref.txt"), encoding="utf-8") as f:
                reference = f.read().strip()
            whole = sound.seconds(os.path.join(self.folder, "ref.wav"))
            self.expects = lambda t: voice.length(t, reference, whole)
            texts = pieces(self.text, self.expects)
            for text, raw in zip(texts, voice.ask(self.folder, texts)):
                done += 1
                a = np.frombuffer(raw, "<f4")
                if self.bend:
                    a = reshaped(a, self.rate, dict(zip(("widen", "snap", "hold"), self.bend)))
                yield text, machine.body(coloured(a, self.rate, colour), self.rate, self.name, self.much)
        # What has begun in one voice is not read on in another
        if not done:
            yield from self._piper()

    def _piper(self):
        from piper import SynthesisConfig

        how, speaker, slow = self.how, None, None
        if self.own:
            reader, how = piper(self.own), {}
        else:
            reader, speaker, slow = piper(os.path.join(os.environ["SAY_READERS"], how["reader"], "voice.onnx")), how["speaker"], how["slow"]
        self.rate, self.pause = reader.config.sample_rate, how.get("pause", BREATH)
        # Measured with GLaDOS, 56 lines, half of them within 0.4 seconds
        self.expects = lambda t: (0.06 * len(t) + 0.6 * voice.stops(t)) * (slow or 1)
        if self.bend:
            # Whose melody is made anyway gets the notes of the machine in the same go
            widen, snap, hold = self.bend
            how = how | {"widen": how.get("widen", 1) * widen, "snap": max(how.get("snap", 0), snap), "hold": hold}
        for text in sentences(self.text):
            chunks = [c.audio_float_array for c in reader.synthesize(text, SynthesisConfig(speaker_id=speaker, length_scale=slow))]
            if chunks:
                a = coloured(reshaped(np.concatenate(chunks), self.rate, how), self.rate, how.get("colour", ""))
                yield text, machine.body(a, self.rate, self.name, self.much)
