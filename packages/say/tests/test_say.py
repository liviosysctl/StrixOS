# What happens when something is missing or broken off. The player and the speech model are stand-ins
# here: a program that takes sound out of its pipe as fast as a loudspeaker does, and one that answers
# in the way of voice.py.
import os
import signal
import stat
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, HERE)
import numpy as np  # noqa: E402

import cast  # noqa: E402
import machine  # noqa: E402
import melody  # noqa: E402
import sound  # noqa: E402
import voice  # noqa: E402

PLAYER = """
import os, sys, time
log = open(os.environ["LOG"], "a")
print("player", os.getpid(), file=log, flush=True)
if os.environ.get("DEAF"): time.sleep(60)
if os.environ.get("GONE"): sys.exit(1)
rate = int(sys.argv[sys.argv.index("--rate") + 1])
while part := os.read(0, 2 * rate // 50): time.sleep(len(part) / 2 / rate)
print("over", time.time(), file=log, flush=True)
"""
MODEL = """
import json, os, signal, sys, time
sys.path.insert(0, HERE)
import voice, fcntl, socket
if sys.argv[-1] != "serve": sys.exit(0)
mode = open(os.path.join(voice.DATA, "mode")).read()
lock = open(voice.SOCKET + ".lock", "w"); fcntl.flock(lock, fcntl.LOCK_EX); lock.write(str(os.getpid())); lock.flush()
if mode == "full": sys.exit(1)
if os.path.exists(voice.SOCKET): os.unlink(voice.SOCKET)
s = socket.socket(socket.AF_UNIX); s.bind(voice.SOCKET); s.listen(8)
while True:
    peer = s.accept()[0]
    if mode == "deaf": time.sleep(60)
    want = json.loads(peer.makefile().readline())
    for n, text in enumerate(want["pieces"]):
        if mode == "dies" and n == 1 and not os.path.exists(os.path.join(voice.DATA, "died")):
            open(os.path.join(voice.DATA, "died"), "w"); os._exit(9)
        a = b"".join([bytes(4000), b"\\x00\\x00\\x00\\x3e\\x00\\x00\\x00\\xbe" * 12000])
        peer.sendall(b'{"samples": %d}\\n' % (len(a) // 4) + a)
    peer.close()
"""


def program(path, text):
    with open(path, "w") as f:
        f.write("#!%s -Es\n" % sys.executable + textwrap.dedent(text))
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


class Say(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        root = self.folder.name
        self.run, self.data = root + "/run", root + "/data/strix/voices"
        self.log = root + "/log"
        os.makedirs(self.run)
        os.makedirs(self.data + "/engine")
        os.makedirs(root + "/bin")
        program(root + "/bin/pw-play", PLAYER)
        self.env = os.environ | {
            "XDG_RUNTIME_DIR": self.run, "XDG_DATA_HOME": root + "/data", "STRIX_ID": "strix", "LOG": self.log,
            "PATH": root + "/bin:" + os.environ["PATH"], "STRIX_VOICE_PATIENCE": "3",
        }

    def tearDown(self):
        self.say("--cool").wait()
        self.folder.cleanup()

    def cast(self, mode):
        """A voice with a reference, and a model that behaves so"""
        os.makedirs(self.data + "/wheatley")
        sound.write(self.data + "/wheatley/ref.wav", np.zeros(48000), 24000)
        for path, text in (("/wheatley/ref.txt", "Five words in two seconds."), ("/mode", mode)):
            with open(self.data + path, "w") as f:
                f.write(text)
        program(self.data + "/engine/python", MODEL.replace("HERE", repr(HERE)))

    def say(self, *args, **env):
        return subprocess.Popen([sys.executable, "-Es", HERE + "/say.py", *args], env=self.env | env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def players(self):
        with open(self.log) as f:
            return [line.split() for line in f]

    def alive(self, pid):
        try:
            os.kill(int(pid), 0)
            return open("/proc/%s/stat" % pid).read().split()[2] != "Z"
        except (ProcessLookupError, FileNotFoundError):
            return False

    def test_a_line_is_heard_after_the_gong(self):
        self.cast("well")
        began = time.time()
        p = self.say("--voice", "wheatley", "--wait", "1.5", "--", "It is up.")
        self.assertRegex(p.stdout.readline(), r"^speaking \d+\.\d\d$")
        self.assertGreater(time.time() - began, 1.4)
        self.assertLess(time.time() - began, 2.2)
        self.assertEqual(p.wait(), 0)
        self.assertEqual([x[0] for x in self.players()], ["player", "over"])

    def test_nothing_plays(self):
        for how in ("DEAF", "GONE"):
            p = self.say("--", "It is up.", **{how: "1"})
            self.assertEqual((p.communicate()[0], p.returncode), ("", 1), how)
        self.assertFalse(any(self.alive(x[1]) for x in self.players()))

    def test_no_player_at_all(self):
        os.unlink(os.path.dirname(self.run) + "/bin/pw-play")
        p = self.say("--", "It is up.", PATH=os.path.dirname(self.run) + "/bin")
        self.assertEqual((p.communicate()[0], p.returncode), ("", 1))

    def test_told_to_stop(self):
        self.cast("well")
        p = self.say("--voice", "wheatley", "--", "One. " * 60)
        p.stdout.readline()
        p.send_signal(signal.SIGTERM)
        self.assertEqual(p.wait(1), 143)
        self.assertFalse(self.alive(self.players()[0][1]))
        self.assertEqual([f for f in os.listdir(self.run) if f.startswith("say.")], [])

    def test_two_lines_one_after_the_other(self):
        self.cast("well")
        lines = [self.say("--voice", "wheatley", "--", "It is up.") for _ in range(2)]
        self.assertEqual([p.wait() for p in lines], [0, 0])
        self.assertEqual([x[0] for x in self.players()], ["player", "over", "player", "over"])

    def test_model_is_gone_or_has_no_room(self):
        """Then a reader speaks, and at once"""
        self.cast("full")
        out = self.data + "/out.wav"
        for _ in range(2):
            began = time.time()
            self.assertEqual(self.say("--voice", "wheatley", "--", "It is up.", out).wait(), 0)
            self.assertLess(time.time() - began, 3.5)
            self.assertEqual(sound.read(out)[1], 22050)
            os.unlink(out)
            # Its Python was collected with the garbage
            program(self.data + "/engine/python", "")
            with open(self.data + "/engine/python", "w") as f:
                f.write("#!/bin/sh\nexec /nix/store/none/bin/python3 \"$@\"\n")

    def test_model_does_not_answer(self):
        self.cast("deaf")
        out = self.data + "/out.wav"
        self.assertEqual(self.say("--voice", "wheatley", "--", "It is up.", out).wait(), 0)
        self.assertEqual(sound.read(out)[1], 22050)

    def test_model_is_killed_half_way(self):
        """It is started again for the rest, in the same voice"""
        self.cast("dies")
        out = self.data + "/out.wav"
        text = "One two three four five six seven eight nine ten eleven twelve. " * 6
        self.assertEqual(self.say("--voice", "wheatley", "--", text, out).wait(), 0)
        a, rate = sound.read(out)
        self.assertEqual(rate, 24000)
        with open(self.data + "/wheatley/ref.txt") as f:
            said = f.read()
        self.assertGreater(len(a) / rate, len(cast.pieces(text, lambda t: voice.length(t, said, 2.0))) * 0.9)

    def test_nothing_to_say(self):
        p = self.say("--", "✅ …")
        self.assertEqual((p.communicate()[0], p.returncode), ("", 0))


class Pieces(unittest.TestCase):
    def test_pieces(self):
        long = lambda t: len(t) / 15  # noqa: E731
        self.assertEqual(cast.pieces("Hi. Go.", long), ["Hi. Go."])
        text = "Good morning. " + "Seven things are due, three of them today. " * 12 + "Bye."
        parts = cast.pieces(text.strip(), long)
        self.assertEqual(" ".join(parts), text.strip())
        self.assertLess(long(parts[0]), 6)
        self.assertGreater(len(parts), 2)
        self.assertTrue(all(cast.SOON <= long(p) <= cast.WHOLE + cast.SOON for p in parts))
        self.assertGreater(len(cast.pieces("one, " * 100 + "two", long)), 1)


class Sound(unittest.TestCase):
    def test_loudness(self):
        """A tone of 997 Hz at -20 dB of full is -23 LUFS in one channel, by definition"""
        for rate in (22050, 24000, 48000):
            tone = 0.1 * np.sin(2 * np.pi * 997 * np.arange(3 * rate) / rate)
            self.assertAlmostEqual(sound.loudness(tone, rate), -23.0, delta=0.1)
            self.assertAlmostEqual(sound.loudness(sound.levelled(tone, rate), rate), sound.LEVEL, delta=0.1)

    def test_ceiling(self):
        """A burst is held down, and the line around it stays as loud as every other"""
        line = 0.05 * np.sin(2 * np.pi * 440 * np.arange(48000) / 24000)
        line[24000:24040] += 0.9 * np.hanning(40)
        a = sound.levelled(line, 24000)
        self.assertLessEqual(20 * np.log10(np.abs(a).max()), sound.CEILING + 0.01)
        self.assertAlmostEqual(sound.loudness(a, 24000), sound.LEVEL, delta=0.3)


class Machine(unittest.TestCase):
    def setUp(self):
        """A voice whose pitch swings by a third, once a second"""
        self.rate = 24000
        t = np.arange(4 * self.rate) / self.rate
        turns = np.cumsum(140 * 2 ** (0.3 * np.sin(2 * np.pi * 1.1 * t))) / self.rate
        self.voice = 0.3 * sum(np.sin(2 * np.pi * k * turns) / k for k in range(1, 9))

    def held(self, a):
        pitch = melody.track(a, self.rate)
        tone = 12 * np.log2(pitch[pitch > 0] / 440)
        return np.mean(np.abs(tone[5:] - tone[:-5]) < 0.15)

    def test_every_strength(self):
        """The stronger, the more of the pitch is held; GLaDOS is left alone"""
        found = []
        for much in ("off", "light", "medium", "strong"):
            bend = machine.bend("space", much)
            how = dict(zip(("widen", "snap", "hold"), bend)) if bend else {}
            a = machine.body(cast.reshaped(self.voice, self.rate, how), self.rate, "space", much)
            self.assertEqual(len(a), len(self.voice))
            found.append(self.held(a))
        self.assertEqual(found, sorted(found))
        self.assertGreater(found[2], found[0] + 0.2)
        self.assertIsNone(machine.bend("glados", "strong"))
        self.assertIs(machine.body(self.voice, self.rate, "glados", "strong"), self.voice)

    def test_the_file(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(machine.strength("space", folder), machine.MIDDLE)
            with open(folder + "/machine", "w") as f:
                f.write("space strong\nall light\n\nanger loud\nwheatley off\n")
            self.assertEqual([machine.strength(n, folder) for n in ("space", "morality", "anger", "wheatley")], ["strong", "light", machine.MIDDLE, "off"])


class Voice(unittest.TestCase):
    def test_pace(self):
        """Half as many syllables as the reference take half as long, and a breath after each sentence"""
        said = "One two three four, five six eight nine ten twelve."
        self.assertEqual((voice.syllables(said), voice.syllables("Deg, C, I, NAS, W, made, wanted")), (10, 10))
        self.assertAlmostEqual(voice.length("One two three four five.", said, 10 + voice.PAUSE), 5 / voice.PACE + voice.PAUSE)
        self.assertEqual(voice.length("Hi", said, 5), 0.6)


if __name__ == "__main__":
    unittest.main()
