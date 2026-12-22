# What happens to the sound of a line after it was read (packages/say): its ends are cut to what is
# said, every voice is brought to one loudness, and a little of a hall is laid around it, since it is
# an announcement and not a voice in the room. All of it works on pieces, so the first is heard while
# the next one is still made.
import functools
import os
import wave

import numpy as np

# The loudness of every voice, in LUFS (EBU R 128, ITU-R BS.1770). It is where GLaDOS stood before all
# were measured the same way: about 9 dB over the gong and 18 over the hydraulics
LEVEL = -19.5
# The highest a sample may go, in dB below full
CEILING = -1.5


def read(path):
    """A file of one channel and 16 bits, and its rate"""
    with wave.open(path, "rb") as w:
        return np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float32) / 32768, w.getframerate()


def seconds(path):
    with wave.open(path, "rb") as w:
        return w.getnframes() / w.getframerate()


def write(path, a, rate):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((np.clip(a, -1, 1) * 32767).astype("<i2").tobytes())


@functools.lru_cache(2)
def _ear(size, rate):
    """How the ear weighs a sound, for each frequency: a shelf for the head and a cut below, of BS.1770"""
    z = np.exp(-2j * np.pi * np.arange(size // 2 + 1) / size)
    zz = z * z
    k, q, gain = np.tan(np.pi * 1681.974450955533 / rate), 0.7071752369554196, 10 ** (3.999843853973347 / 20)
    b = gain**0.4996667741545416
    head = (gain + b * k / q + k * k + 2 * (k * k - gain) * z + (gain - b * k / q + k * k) * zz) / (1 + k / q + k * k + 2 * (k * k - 1) * z + (1 - k / q + k * k) * zz)
    k, q = np.tan(np.pi * 38.13547087602444 / rate), 0.5003270373238773
    return head * (1 - 2 * z + zz) / (1 + k / q + k * k + 2 * (k * k - 1) * z + (1 - k / q + k * k) * zz)


def _weigh(a, rate):
    size = 1 << (len(a) + rate // 10).bit_length()
    return np.fft.irfft(np.fft.rfft(a, size) * _ear(size, rate), size)[: len(a)]


def loudness(a, rate):
    """Integrated loudness in LUFS: blocks of 0.4 s, those far below the others left out"""
    block, hop = int(0.4 * rate), int(0.1 * rate)
    if len(a) < block:
        a = np.pad(a, (0, block - len(a)))
    power = np.concatenate(([0.0], np.cumsum(_weigh(a, rate) ** 2)))
    starts = np.arange(0, len(a) - block + 1, hop)
    blocks = np.maximum((power[starts + block] - power[starts]) / block, 1e-12)
    level = -0.691 + 10 * np.log10(blocks)
    if not (level > -70).any():
        return -70.0
    gate = -0.691 + 10 * np.log10(blocks[level > -70].mean()) - 10
    return -0.691 + 10 * np.log10(blocks[(level > -70) & (level > gate)].mean())


def held(a, rate):
    """What goes over the ceiling, the burst of a consonant for the most part, held down for these few
    milliseconds"""
    most, step = 10 ** (CEILING / 20), rate // 1000
    if len(a) < 20 * step:
        return np.clip(a, -most, most)
    # The highest of each millisecond and of the four before and after it
    high = np.abs(np.pad(a, (0, -len(a) % step))).reshape(-1, step).max(axis=1)
    around = np.lib.stride_tricks.sliding_window_view(np.pad(high, 4), 9).max(axis=1)
    hold = np.minimum(1.0, most / np.maximum(around, 1e-9))
    # Down and up again within what was looked ahead, so the ceiling holds everywhere
    hold = np.convolve(np.pad(hold, 2, mode="edge"), np.array([1, 2, 3, 2, 1]) / 9, "valid")
    return a * np.interp(np.arange(len(a)), (np.arange(len(hold)) + 0.5) * step, hold)


def levelled(a, rate):
    """As loud as every other voice, and nowhere over the ceiling. One burst does not make a whole line quiet:
    it is held down, and what is missing then is made up for"""
    for _ in range(3):
        a = a * 10 ** ((LEVEL - loudness(a, rate)) / 20)
        if np.abs(a).max() <= 10 ** (CEILING / 20):
            break
        a = held(a, rate)
    return a


def trimmed(a, rate, before=0.03, after=0.06):
    """From just before the first sound to just after the last, with soft ends"""
    hop = rate // 100
    frames = len(a) // hop
    if frames < 3:
        return a
    size = np.sqrt(np.mean(a[: frames * hop].reshape(frames, hop) ** 2, axis=1)) + 1e-9
    loud = np.flatnonzero(size > np.percentile(size, 95) * 0.01)
    begin, end = max(0, loud[0] * hop - int(before * rate)), min(len(a), (loud[-1] + 1) * hop + int(after * rate))
    out = a[begin:end].copy()
    for count, edge in ((int(0.005 * rate), slice(None)), (int(0.03 * rate), slice(None, None, -1))):
        count = min(count, len(out) // 2)
        out[edge][:count] *= np.linspace(0, 1, count)
    return out


class Room:
    """A little of a hall. sox makes it (reverb 20 60 35): the build keeps what it answers to a single
    click, for each rate, and to lay that over a sound is the same as sox does (measured: 130 dB apart)"""

    def __init__(self, rate):
        self.answer = 2 * np.fromfile(os.path.join(os.path.dirname(os.path.realpath(__file__)), "room-%d.f32" % rate), "<f4")
        # How long a sound still rings after its end, in samples
        self.rings = len(self.answer) - 1

    def __call__(self, a):
        size = len(a) + self.rings
        wide = 1 << (size - 1).bit_length()
        return np.fft.irfft(np.fft.rfft(a, wide) * np.fft.rfft(self.answer, wide), wide)[:size]
