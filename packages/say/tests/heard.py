# heard.py FILE.wav: a line that was read is a line: long enough, as loud as every other voice, not over
# the ceiling, beginning at once and ending softly. The build asks it of every reader. The bounds are wide:
# a reader says nothing twice in the same way.
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import numpy as np  # noqa: E402

import sound  # noqa: E402

a, rate = sound.read(sys.argv[1])
size = np.sqrt(np.mean(a[: len(a) // 441 * 441].reshape(-1, 441) ** 2, axis=1))
found = {
    "seconds": (len(a) / rate, 2, 12),
    "loudness in LUFS": (sound.loudness(a, rate), sound.LEVEL - 4, sound.LEVEL + 1),
    "highest sample in dB": (20 * np.log10(np.abs(a).max()), -20, sound.CEILING + 0.1),
    "silence before it in seconds": (np.argmax(size > size.max() / 30) * 441 / rate, 0, 0.15),
    "its last sound against the loudest in dB": (20 * np.log10(size[-1] / size.max() + 1e-9), -200, -40),
}
wrong = [n for n, (is_, least, most) in found.items() if not least <= is_ <= most]
print(sys.argv[1], ", ".join("%s %.2f" % (n, v[0]) for n, v in found.items()))
sys.exit("not as it should be: " + ", ".join(wrong) if wrong else 0)
