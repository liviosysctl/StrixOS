# The voices that are cast after a reference (packages/say): a line of somebody talking, a few
# seconds long, and what is said in it, and a speech model on this machine reads any text in that
# voice. The reference of a voice lies in ~/.local/share/<id>/voices/NAME/ref.wav with ref.txt
# beside it, the model and what it runs on in ~/.local/share/<id>/voices/engine (a Python of
# its own, OmniVoice, github.com/k2-fsa/OmniVoice, and the graphics card). Neither is part
# of StrixOS: without them the readers of Piper speak, as before. Nothing leaves the machine.
#
#   voice.py warm    starts the model, if there is one and it does not run
#   voice.py cool    ends it at once and gives back what it holds: a game begins
#   voice.py prepare makes what is made once: the file the model is loaded from (1.2 GB, in the folder of the
#                    engine) and what the model hears in each reference (ref.npz beside it)
#   voice.py serve   the model itself: started with the Python of the engine, never by hand
#
# Nothing of it runs until a line is near (the shell says when: ApVoice.warm). Its socket is there
# from the first moment, so a line that comes while the model still loads waits for it, two
# seconds, and is not read by somebody else. When no line came for a minute and a half it ends and
# holds nothing, neither memory nor the card: it takes less time to start again (1.7 seconds, 2.4 if
# its files have to come from the disk) than somebody needs to come down after the gong. It does not
# start while the card is nearly full: a game comes first.
#
# Asked for a line, in one line of JSON: {"voice": FOLDER, "pieces": [TEXT, ...]}. It answers for each
# piece with a line of JSON, {"samples": N}, and N samples behind it, 24000 a second, 32 bits each;
# so the first piece is heard while the next one is made.
import ctypes
import fcntl
import json
import os
import re
import signal
import socket
import subprocess
import sys
import time

ID = os.environ.get("STRIX_ID", "strix")
DATA = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), ID, "voices")
ENGINE = os.path.join(DATA, "engine", "python")
LEAN = os.path.join(DATA, "engine", "lean.safetensors")
SOCKET = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", ID + "-cast.sock")
# Seconds without a line until the model ends
IDLE = float(os.environ.get("STRIX_VOICE_IDLE", "90"))
# What a piece may take: the first while the model still loads, and every other
PATIENCE = float(os.environ.get("STRIX_VOICE_PATIENCE", "7"))
# What it needs of the card, in MiB
ROOM = 1900
RATE = 24000
# The breath after a sentence, in seconds
PAUSE = 0.28
# The silences the model leaves at the ends, which are cut off, are made up for by reading slower
PACE = 0.95


def syllables(text):
    """How much there is to say: the groups of vowels of each word, and each letter that is spelled"""
    count = 0
    for word in re.findall(r"[^\W\d_]+(?:'[^\W\d_]+)?", text):
        if word.isupper() and word not in ("NAS", "RAM", "LAN", "ISO", "JSON", "RAID", "BIOS"):
            count += len(word) + 2 * word.count("W")
        else:
            count += max(1, len(re.findall(r"[aeiouyäöü]+", re.sub(r"(?<=[^aeiouyl])e$|(?<=[^dt])ed$", "", word.lower()))))
    return count


def stops(text):
    return len(re.findall(r"[.!?]+", text))


def length(text, said, seconds):
    """How long a text takes in the voice of a reference that says `said` in `seconds`: at its pace,
    with a breath after each sentence. Left to itself the model hurries, and drops a short sentence
    now and then. Counted in words it still was up to a fifth faster than its references, and more of
    it was misheard (6.2 of 100 words, 4.2 with syllables)"""
    pace = PACE * syllables(said) / max(1.0, seconds - PAUSE * stops(said))
    return max(0.6, syllables(text) / pace + PAUSE * stops(text))


# ---------------------------------------------------------------- Who asks
def there(folder):
    """This voice can be cast: it has a reference, and there is a model to read it"""
    return all(os.path.isfile(os.path.join(folder, f)) for f in ("ref.wav", "ref.txt")) and os.access(ENGINE, os.X_OK)


def held():
    """Somebody holds the lock of the model: it runs, or it is just starting"""
    try:
        with open(SOCKET + ".lock") as lock:
            fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except FileNotFoundError:
        return False
    except OSError:
        return True


def start():
    """Starts the model on its own, so it outlives who asked for it"""
    return subprocess.Popen(
        [ENGINE, "-B", os.path.abspath(__file__), "serve"],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
    )


def connect(until):
    """A connection to the model, started if it does not run; None when it cannot be had"""
    begun = None
    while time.monotonic() < until:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            s.connect(SOCKET)
            return s
        except OSError:
            s.close()
        if begun is None and not held():
            try:
                begun = start()
            except OSError:
                return None
        # It said no: no room on the card, or its Python is gone
        elif begun is not None and begun.poll() is not None and not held():
            return None
        time.sleep(0.01)
    return None


def ask(folder, pieces):
    """The sound of each piece in the voice of `folder`, as bytes, one after the other. It simply stops
    when the model cannot: who asks counts them"""
    done, until = 0, time.monotonic() + PATIENCE
    while done < len(pieces) and (s := connect(until)):
        with s:
            try:
                s.settimeout(max(0.1, until - time.monotonic()))
                s.sendall((json.dumps({"voice": folder, "pieces": pieces[done:]}) + "\n").encode())
                answer = s.makefile("rb")
                while done < len(pieces) and (told := answer.readline()):
                    count = json.loads(told).get("samples")
                    if not count:
                        return
                    sound = answer.read(4 * count)
                    if len(sound) < 4 * count:
                        break
                    done += 1
                    yield sound
                    until = time.monotonic() + PATIENCE
                    s.settimeout(PATIENCE)
            except (TimeoutError, ValueError):
                return
            except OSError:
                pass
        # It was ended while it was asked, or had just sat out its last minute: the rest is asked of the next
        # one. The old one still takes calls for a moment
        time.sleep(0.03)


def cool():
    """Ends the model, whatever it is doing"""
    if held():
        try:
            os.kill(int(open(SOCKET + ".lock").read()), signal.SIGTERM)
        except (OSError, ValueError):
            pass


# ---------------------------------------------------------------- The model
class Memory(ctypes.Structure):
    _fields_ = [("total", ctypes.c_ulonglong), ("free", ctypes.c_ulonglong), ("used", ctypes.c_ulonglong)]


def free():
    """What is free on the card in MiB, asked of the driver before anything heavy is loaded"""
    nvml, card, memory = ctypes.CDLL("libnvidia-ml.so.1"), ctypes.c_void_p(), Memory()
    if nvml.nvmlInit_v2() or nvml.nvmlDeviceGetHandleByIndex_v2(0, ctypes.byref(card)) or nvml.nvmlDeviceGetMemoryInfo(card, ctypes.byref(memory)):
        return 0
    return memory.free >> 20


def prepare():
    """Everything that is made once, for all voices: the file the model is loaded from, and what is heard
    in each reference. A line that finds something missing makes it too, but then it is read by
    somebody else this once: it takes too long to wait for"""
    import model

    if not os.path.exists(LEAN):
        model.lean(LEAN)
    folders = [os.path.join(DATA, n) for n in sorted(os.listdir(DATA)) if there(os.path.join(DATA, n))]
    if new := [f for f in folders if model.heard(f) is None]:
        model.listen(new)
    return 0


def serve():
    # One model at a time: while the first is still loading, every line that comes would start
    # another. Who does not get the lock leaves at once
    lock = os.open(SOCKET + ".lock", os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0
    os.ftruncate(lock, 0)
    os.write(lock, str(os.getpid()).encode())

    def leave(*_):
        # At once, in the middle of whatever it does: the driver gives back what the card held
        if os.path.exists(SOCKET):
            os.unlink(SOCKET)
        os._exit(0)

    signal.signal(signal.SIGTERM, leave)
    # A game comes first
    if free() < ROOM:
        return 1
    # What a model that was killed left behind
    if os.path.exists(SOCKET):
        os.unlink(SOCKET)
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    listener.bind(SOCKET)
    os.chmod(SOCKET, 0o600)
    listener.listen(8)
    try:
        import model as speech

        if not os.path.exists(LEAN):
            speech.lean(LEAN)
        model, tokens = speech.Model(LEAN), speech.Words()
        listener.settimeout(IDLE)
        while True:
            try:
                peer = listener.accept()[0]
            except socket.timeout:
                return 0
            with peer:
                try:
                    peer.setblocking(True)
                    peer.settimeout(5)
                    want = json.loads(peer.makefile().readline())
                    folder = want["voice"]
                    if (heard := speech.heard(folder)) is None:
                        # The first time. Another process listens to it, so this one never holds what that takes
                        subprocess.run([sys.executable, "-B", os.path.abspath(__file__), "listen", folder], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        heard = speech.heard(folder)
                    codes, said, seconds = heard["codes"], str(heard["text"]), float(heard["seconds"])
                    for text in want["pieces"]:
                        # The same line sounds the same every time
                        sound = model.say(tokens.ids(text, said), codes, min(speech.LONGEST, length(text, said, seconds)), seed=sum(text.encode()) + len(text))
                        peer.sendall(b'{"samples": %d}\n' % len(sound) + sound.astype("<f4").tobytes())
                except Exception as error:  # one bad line must not end the model
                    try:
                        peer.sendall((json.dumps({"error": str(error)}) + "\n").encode())
                    except OSError:
                        pass
            # What a line needed is given back at once: the card is not ours alone
            model.rest()
    finally:
        leave()


def main(argv):
    if argv[1:] == ["warm"]:
        if os.access(ENGINE, os.X_OK) and not held():
            start()
        return 0
    if argv[1:] == ["cool"]:
        cool()
        return 0
    if argv[1:] == ["serve"]:
        return serve()
    if argv[1:2] == ["listen"] and len(argv) == 3:
        import model

        model.listen(argv[2:])
        return 0
    if argv[1:] == ["prepare"]:
        # With the Python of the engine, which has what it takes
        return subprocess.run([ENGINE, "-B", os.path.abspath(__file__), "made"]).returncode if os.access(ENGINE, os.X_OK) else 1
    if argv[1:] == ["made"]:
        return prepare()
    print("usage: voice.py warm | cool | prepare | serve", file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv))
