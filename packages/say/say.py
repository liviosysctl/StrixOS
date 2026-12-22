# <id>-say [--voice NAME] [--wait SECONDS] TEXT [OUT.wav]: reads a line aloud in the voice of one of
# the staff of Aperture (default.nix says how the voices are made).
#
#   --wait SECONDS   the line is made at once but not heard before these seconds are over: the gong
#                    rings meanwhile. When it is heard, `speaking SECONDS` is printed, how long
#                    it takes, so the shell writes the line at the pace it is spoken
#   OUT.wav          the line is kept as a file and not played
#   --warm           a line is near: starts the model of the voices that are cast, if it does not run
#   --cool           ends that model at once: a game begins
#   --prepare        makes what that model needs once, half a minute (voices.sh of ApertureAssets does it)
#
# It ends with 0 when the line was heard, and with 1 when nobody could hear it: there is nothing to
# play it on. Told to stop (SIGTERM), it is silent at once and leaves nothing behind.
import fcntl
import os
import queue
import signal
import sys
import threading
import time

BEGAN = time.monotonic()

import numpy as np  # noqa: E402

import cast  # noqa: E402
import player  # noqa: E402
import sound  # noqa: E402
import voice  # noqa: E402
import words  # noqa: E402

USAGE = "usage: %s-say [--voice NAME] [--wait SECONDS] TEXT [OUT.wav] | --warm | --cool | --prepare" % voice.ID
# How long a line waits for the one before it, in seconds: two at once are understood by nobody
TURN = 30


def made(name, text, put):
    """Makes the line and hands over each piece as it is to be heard, as soon as it is there: (sound, rate,
    seconds that are still to come after it); None at the end"""
    try:
        reading, room, silence = cast.Reading(name, text), None, np.zeros(0)
        for said, a in reading.parts():
            room = room or sound.Room(reading.rate)
            a = sound.levelled(room(sound.trimmed(a, reading.rate)), reading.rate)
            text = text[len(said) + 1 :]
            put((np.concatenate((silence, a)), reading.rate, reading.expects(text) if text else 0))
            # The hall rings on into the breath
            silence = np.zeros(max(0, int(reading.pause * reading.rate) - room.rings))
    finally:
        put(None)


def keep(line, out):
    parts = list(iter(line.get, None))
    if parts:
        sound.write(out, np.concatenate([p[0] for p in parts]), parts[0][1])
    return 0 if parts else 1


def turn():
    """Waits until nobody else speaks; the lock is let go with the process"""
    lock = os.open(os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", voice.ID + "-say.lock"), os.O_RDWR | os.O_CREAT, 0o600)
    until = time.monotonic() + TURN
    while time.monotonic() < until:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return True
        except OSError:
            time.sleep(0.02)
    return False


def play(line, wait):
    parts, ended = [line.get()], False
    if parts[0] is None or not turn():
        return 1
    time.sleep(max(0.0, BEGAN + wait - time.monotonic()))

    def began():
        """Says how long the line takes: what is made already, and what is expected of the rest"""
        print("speaking %.2f" % (sum(len(p[0]) for p in parts) / parts[0][1] + (0 if ended else parts[-1][2])), flush=True)

    out = player.Player(parts[0][1], began)
    signal.signal(signal.SIGTERM, lambda *_: (out.run.kill(), leave()))
    try:
        given = 0
        while given < len(parts) or not ended:
            # Whatever came meanwhile
            while not ended:
                try:
                    part = line.get_nowait()
                except queue.Empty:
                    break
                ended = part is None
                if part:
                    parts.append(part)
            if given < len(parts):
                out.give(parts[given][0])
                given += 1
            elif not ended:
                out.breathe()
        out.end()
    except player.Silent:
        out.stop()
        return 1
    return 0


def leave():
    cast.tidy()
    os._exit(128 + signal.SIGTERM)


def main(argv):
    name, wait, args = "glados", 0.0, argv[1:]
    try:
        while args and args[0].startswith("--"):
            option = args.pop(0)
            if option == "--":
                break
            if option in ("--warm", "--cool", "--prepare"):
                return voice.main(["voice", option[2:]])
            if option == "--voice":
                name = args.pop(0)
            elif option == "--wait":
                wait = float(args.pop(0))
            else:
                raise ValueError(option)
        text, out = args[0], args[1] if len(args) > 1 else None
    except (IndexError, ValueError):
        print(USAGE, file=sys.stderr)
        return 64
    # The robots do not talk: GLaDOS reports what they did. A name is a word, never a path
    if name in ("atlas", "pbody") or any(c not in "abcdefghijklmnopqrstuvwxyz0123456789-" for c in name) or not name:
        name = "glados"
    said = words.speakable(text)
    # Nothing but signs: there is nothing to say
    if not any(c.isalnum() for c in said):
        return 0
    signal.signal(signal.SIGTERM, lambda *_: leave())
    line = queue.SimpleQueue()
    threading.Thread(target=made, args=(name, said, line.put), daemon=True).start()
    return keep(line, out) if out else play(line, wait)


if __name__ == "__main__":
    status = main(sys.argv)
    sys.stdout.flush()
    # Without the farewells of the libraries, which take longer than a word
    os._exit(status)
