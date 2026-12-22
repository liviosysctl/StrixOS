# Plays a line while it is made (packages/say). pw-play reads it from a pipe that holds a third of a
# second. So it falls silent the moment it is told to; a piece that is late leaves a longer breath and
# not a hole (a player that has to wait for its reader holds up every other sound of the machine);
# and whether the pipe empties says whether anybody hears it: where there is nothing to play on, the
# player waits for ever without a word.
import fcntl
import os
import select
import struct
import subprocess
import termios
import time

import numpy as np

HOLDS = 16384
# How long it may take until something is taken out of the pipe, in seconds: at the beginning, and later
FIRST, LATER = 2.5, 1.5


class Silent(Exception):
    """Nobody plays it"""


class Player:
    def __init__(self, rate, began):
        """`began` is called when the first sound is really taken"""
        self.rate, self.began, self.given = rate, began, 0
        self.run = subprocess.Popen(
            ["pw-play", "--raw", "--rate", str(rate), "--channels", "1", "--format", "s16", "--media-role=Notification", "--volume=0.9", "-"],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, bufsize=0,
        )
        self.pipe = self.run.stdin.fileno()
        fcntl.fcntl(self.pipe, fcntl.F_SETPIPE_SZ, HOLDS)
        os.set_blocking(self.pipe, False)

    def waits(self):
        """How many bytes nobody has taken yet"""
        return struct.unpack("i", fcntl.ioctl(self.pipe, termios.FIONREAD, b"\0" * 4))[0]

    def _taken(self):
        if self.began and self.waits() < self.given:
            self.began()
            self.began = None

    def give(self, sound):
        """Hands over a piece of sound; returns when all of it is in the pipe"""
        left = memoryview((np.clip(sound, -1, 1) * 32767).astype("<i2").tobytes())
        moved = time.monotonic()
        while left:
            if self.run.poll() is not None or time.monotonic() - moved > (FIRST if self.began else LATER):
                raise Silent
            if select.select([], [self.pipe], [], 0.02)[1]:
                try:
                    count = os.write(self.pipe, left[:4096])
                except (BlockingIOError, BrokenPipeError):
                    continue
                self.given += count
                left, moved = left[count:], time.monotonic()
            self._taken()

    def breathe(self):
        """The next piece is not there yet: silence, and no more of it than keeps the player going"""
        if self.waits() < HOLDS // 2:
            self.give(np.zeros(self.rate // 25))
        else:
            time.sleep(0.01)
        self._taken()

    def end(self):
        """Lets it play what it still has"""
        until = time.monotonic() + FIRST
        while self.began:
            if self.run.poll() is not None or time.monotonic() > until:
                raise Silent
            time.sleep(0.005)
            self._taken()
        rest = self.waits() / 2 / self.rate
        self.run.stdin.close()
        try:
            self.run.wait(rest + 2)
        except subprocess.TimeoutExpired:
            self.stop()

    def stop(self):
        self.run.kill()
        self.run.wait()
