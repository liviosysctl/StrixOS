# The voices that are cast after a reference (packages/say): a line of somebody talking, a few
# seconds long, and what is said in it, and a speech model on this machine reads any text in that
# voice. The reference of a voice lies in ~/.local/share/<id>/voices/NAME/ref.wav with ref.txt
# beside it, the model and what it runs on in ~/.local/share/<id>/voices/engine (a Python of
# its own with OmniVoice, github.com/k2-fsa/OmniVoice, and the graphics card). Neither is part
# of StrixOS: without them the readers of Piper speak, as before. Nothing leaves the machine.
#
#   voice.py ask DIR TEXT OUT.wav   asks the model for TEXT in the voice of DIR. It answers within
#                                   a second once it runs; if it does not run, it is started for
#                                   the next line and this one fails (exit 1): Piper reads it
#   voice.py warm                   starts the model, if there is one and it does not run
#   voice.py serve                  the model itself: started by the two above with the Python
#                                   of the engine, never by hand
#
# The model stays on the graphics card while lines come (two gigabytes of it). When none came
# for five minutes it moves into main memory and leaves the card to whoever needs it; the next
# line brings it back within a second or two. After three hours without a line it ends. It
# does not start while the card is nearly full: a game comes first.
import json
import os
import re
import socket
import subprocess
import sys
import time

ID = os.environ.get("STRIX_ID", "strix")
DATA = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), ID, "voices")
ENGINE = os.path.join(DATA, "engine", "python")
SOCKET = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", ID + "-voice.sock")
# Seconds without a line until the model leaves the card, and until it ends
PARK = float(os.environ.get("STRIX_VOICE_PARK", "300"))
IDLE = 3 * 60 * 60
# What a line may take: the first after the start is slow, every other well under a second
PATIENCE = float(os.environ.get("STRIX_VOICE_PATIENCE", "8"))
# The breath after a sentence, in seconds
PAUSE = 0.28


def words(text):
    return len(re.findall(r"[A-Za-z0-9']+", text))


def stops(text):
    return len(re.findall(r"[.!?]+", text))


def running():
    """A connection to the model, or None when it does not run"""
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(1)
        s.connect(SOCKET)
        return s
    except OSError:
        return None


def start():
    """Starts the model on its own, so it outlives who asked for it"""
    if not os.access(ENGINE, os.X_OK):
        return False
    subprocess.Popen(
        [ENGINE, os.path.abspath(__file__), "serve"],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
    )
    return True


def ask(folder, text, out):
    s = running()
    if s is None:
        start()
        return 1
    s.settimeout(PATIENCE)
    try:
        s.sendall((json.dumps({"dir": folder, "text": text, "out": out}) + "\n").encode())
        answer = json.loads(s.makefile().readline() or "{}")
    except (OSError, ValueError):
        return 1
    return 0 if answer.get("ok") else 1


def serve():
    import fcntl
    import signal

    # One model at a time: while the first is still loading, every line that comes would start
    # another. Who does not get the lock leaves at once
    lock = open(SOCKET + ".lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0
    # Told to end, it ends as if by itself, and takes its socket along
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))

    import torch
    import soundfile
    from omnivoice import OmniVoice

    # A game comes first: with less than three gigabytes free the card is left alone
    free, _ = torch.cuda.mem_get_info()
    if free < 3 * 2**30:
        return 1
    # What a model that was killed left behind
    if os.path.exists(SOCKET):
        os.unlink(SOCKET)
    model = OmniVoice.from_pretrained("k2-fsa/OmniVoice", device_map="cuda:0", dtype=torch.float16)
    # The first line of a model takes a quarter of a minute: nobody waits for this one
    model.generate(text="Ready.", instruct="female, moderate pitch")
    torch.cuda.empty_cache()
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    listener.bind(SOCKET)
    os.chmod(SOCKET, 0o600)
    listener.listen(4)
    listener.settimeout(PARK)
    # The reference of each voice, as the model wants it, until its file changes
    cast = {}
    parked, last = False, time.time()
    try:
        while True:
            try:
                peer, _ = listener.accept()
            except socket.timeout:
                if time.time() - last > IDLE:
                    return 0
                if not parked:
                    model.to("cpu")
                    cast.clear()
                    torch.cuda.empty_cache()
                    parked = True
                continue
            with peer:
                try:
                    peer.settimeout(5)
                    want = json.loads(peer.makefile().readline())
                    folder, text, out = want["dir"], want["text"], want["out"]
                    last = time.time()
                    if parked:
                        model.to("cuda:0")
                        parked = False
                    ref = os.path.join(folder, "ref.wav")
                    stamp = os.path.getmtime(ref)
                    if cast.get(folder, (None, 0))[1] != stamp:
                        said = open(os.path.join(folder, "ref.txt"), encoding="utf-8").read().strip()
                        # Words a second while that voice talks: the pauses of the reference taken off
                        pace = words(said) / max(1.0, soundfile.info(ref).duration - PAUSE * stops(said))
                        cast[folder] = (model.create_voice_clone_prompt(ref_audio=ref, ref_text=said), stamp, pace)
                    # The same line sounds the same every time
                    torch.manual_seed(sum(text.encode()) + len(text))
                    began = time.time()
                    # How long the line should take: at the pace of the reference, with a breath after
                    # each sentence. Left to itself the model hurries through short sentences and
                    # drops one now and then (measured: 96 of 100 words kept, 98 with the time given)
                    need = max(0.6, words(text) / cast[folder][2] + PAUSE * stops(text))
                    audio = model.generate(text=text, voice_clone_prompt=cast[folder][0], language="English", duration=need)
                    soundfile.write(out, audio[0], 24000, subtype="PCM_16")
                    # What a line needed is given back at once: the card is not ours alone
                    torch.cuda.empty_cache()
                    answer = {"ok": True, "seconds": len(audio[0]) / 24000, "took": time.time() - began}
                except Exception as error:  # one bad line must not end the model
                    answer = {"ok": False, "error": str(error)}
                try:
                    peer.sendall((json.dumps(answer) + "\n").encode())
                except OSError:
                    pass
    finally:
        listener.close()
        if os.path.exists(SOCKET):
            os.unlink(SOCKET)


def main(argv):
    if len(argv) == 5 and argv[1] == "ask":
        return ask(argv[2], argv[3], argv[4])
    if len(argv) == 2 and argv[1] == "warm":
        s = running()
        if s is None:
            return 0 if start() else 1
        s.close()
        return 0
    if len(argv) == 2 and argv[1] == "serve":
        return serve()
    print("usage: voice.py ask DIR TEXT OUT.wav | warm | serve", file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv))
