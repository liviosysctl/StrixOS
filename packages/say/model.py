# The speech model of the voices that are cast after a reference, with only what a line needs of it
# (voice.py serves it). It is OmniVoice (github.com/k2-fsa/OmniVoice, Apache 2.0): a language model
# of 28 layers fills in the sound of a line, eight codes for each of 25 frames a second, a part of
# them in every step, and a decoder turns the codes into sound.
#
# Its own package holds four gigabytes of memory for that and takes seven seconds to begin. This
# file does the same sums on the same weights (the logits differ from the package's own by as much as
# two runs of it in half precision do), with these differences:
#
#   what is loaded   The language model and the decoder, in half precision, from one file made once
#                    (lean). The part that listens to a reference is not kept: it is used once for
#                    each voice, in a process of its own (listen), and what it heard lies beside
#                    the reference. The tables, of words and of codes, stay on the disk: a line
#                    looks up some rows of them
#   how it loads     Straight from the disk to the graphics card, through a buffer of 16 MB, and
#                    while Python still reads its libraries (Loader)
#   how it reads     The line with the reference and the line without it go through the model one
#                    after the other, each as long as it is: together the short one is padded. Sums
#                    that belong together are one order to the card instead of three
#   who does what    Every kind of order costs the card 20 to 100 ms and as many megabytes of memory
#                    the first time it is given. What is small is done by numpy: looking up,
#                    and choosing the codes of a step
#   steps            16 instead of 32: half the time, and as well understood
#
# It needs torch, numpy and tokenizers, which lie in the engine's own Python.
import ctypes
import glob
import json
import math
import mmap
import os
import re
import struct
import sys
import threading
import types

import numpy as np

RATE = 24000
FRAMES = 25
CODES = 8
MASK = 1024
VOCAB = 1025
LAYERS, HEADS, PAIRS, HEAD, WIDE = 28, 16, 8, 128, 1024
STRIDES = (8, 5, 4, 2, 3)
STEPS = 16
# How much the reference counts, how early the low codes come, and how much chance there is: as the
# model's own settings have them
GUIDANCE, SHIFT, LATER, CHANCE = 2.0, 0.1, 5.0, 5.0
# What stays on the disk
TABLES = ("words", "sounds", "voice")
# The most of a line at once, in seconds: a longer one is said in pieces (cast.py)
LONGEST = 30


# ---------------------------------------------------------------- The files
def source():
    """The folder with the model as it was downloaded"""
    home = os.environ.get("HF_HOME") or os.path.expanduser("~/.cache/huggingface")
    found = sorted(glob.glob(os.path.join(home, "hub", "models--k2-fsa--OmniVoice", "snapshots", "*", "model.safetensors")))
    if not found:
        raise FileNotFoundError("OmniVoice is not in " + home)
    return os.path.dirname(found[-1])


def contents(path):
    """What a file of weights holds: name to (shape, begin, end), counted from its first byte"""
    with open(path, "rb") as f:
        size = struct.unpack("<Q", f.read(8))[0]
        head = json.loads(f.read(size))
    return {k: (v["shape"], 8 + size + v["data_offsets"][0], 8 + size + v["data_offsets"][1]) for k, v in head.items() if k != "__metadata__"}


def lean(path):
    """Writes the file the model is loaded from: what a line needs of the two that were downloaded, in half
    precision, laid out as it is used, the tables last"""
    folder = source()
    files = [os.path.join(folder, n) for n in ("model.safetensors", os.path.join("audio_tokenizer", "model.safetensors"))]
    where = {k: (f, *v) for f in files for k, v in contents(f).items()}

    def read(name):
        file, shape, begin, end = where[name + ".weight" if name + ".weight" in where else name]
        return np.fromfile(file, "<f4", (end - begin) // 4, offset=begin).reshape(shape)

    made = {"heads": lambda: read("audio_heads"), "last": lambda: read("llm.norm")}
    for i in range(LAYERS):
        of = lambda *names, i=i: np.concatenate([np.atleast_2d(read("llm.layers.%d.%s" % (i, n))) for n in names])  # noqa: E731
        made |= {
            "%d.before" % i: lambda of=of: of("input_layernorm")[0], "%d.after" % i: lambda of=of: of("post_attention_layernorm")[0],
            "%d.look" % i: lambda of=of: of("self_attn.q_proj", "self_attn.k_proj", "self_attn.v_proj"),
            "%d.even" % i: lambda of=of: of(*["self_attn.q_norm"] * HEADS, *["self_attn.k_norm"] * PAIRS), "%d.out" % i: lambda of=of: of("self_attn.o_proj"),
            "%d.gate" % i: lambda of=of: of("mlp.gate_proj", "mlp.up_proj"), "%d.down" % i: lambda of=of: of("mlp.down_proj"),
        }
    for name in where:
        if name.startswith("acoustic_decoder."):
            made[name] = lambda name=name: read(name)
    # From a code to what the decoder begins with, three sums in one table
    voice = lambda i: (read("quantizer.quantizers.%d.codebook.embed" % i) @ read("quantizer.quantizers.%d.project_out" % i).T + read("quantizer.quantizers.%d.project_out.bias" % i)) @ read("fc2").T  # noqa: E731
    made |= {"voice": lambda: np.concatenate([voice(i) + read("fc2.bias") / CODES for i in range(CODES)]), "sounds": lambda: read("audio_embeddings"), "words": lambda: read("llm.embed_tokens")}

    part = path + ".part%d" % os.getpid()
    head, at = {"__metadata__": {"format": "pt"}}, 0
    with open(part + ".body", "wb") as out:
        for name, make in made.items():
            made_now = make().astype("<f2")
            head[name] = {"dtype": "F16", "shape": made_now.shape, "data_offsets": [at, at + made_now.nbytes]}
            at += made_now.nbytes
            made_now.tofile(out)
    said = json.dumps(head).encode()
    said += b" " * (-len(said) % 8)
    with open(part, "wb") as out, open(part + ".body", "rb") as body:
        out.write(struct.pack("<Q", len(said)) + said)
        out.flush()
        while os.copy_file_range(body.fileno(), out.fileno(), 2**30):
            pass
    os.unlink(part + ".body")
    os.replace(part, path)


def heard(folder):
    """What was heard in the reference of a voice, None when nobody has listened to it as it is now"""
    ref, kept = (os.path.join(folder, n) for n in ("ref.wav", "ref.npz"))
    if not os.path.exists(kept) or os.path.getmtime(kept) < os.path.getmtime(ref):
        return None
    with open(os.path.join(folder, "ref.txt"), encoding="utf-8") as f:
        said = f.read().strip()
    kept = np.load(kept)
    return kept if str(kept["said"]) == said else None


def listen(folders):
    """Hears the reference in each folder once and keeps what the model wants to know of it, in ref.npz
    beside it. On the processor: it takes some seconds, and nobody waits for it"""
    import torch
    from omnivoice.utils.audio import load_audio, remove_silence
    from omnivoice.utils.text import add_punctuation
    from transformers import HiggsAudioV2TokenizerModel

    ears = HiggsAudioV2TokenizerModel.from_pretrained(os.path.join(source(), "audio_tokenizer")).eval()
    for folder in folders:
        with open(os.path.join(folder, "ref.txt"), encoding="utf-8") as f:
            said = f.read().strip()
        sound = load_audio(os.path.join(folder, "ref.wav"), RATE)
        whole = sound.shape[-1] / RATE
        level = float(np.sqrt(np.mean(sound**2)))
        if 0 < level < 0.1:
            sound = sound * 0.1 / level
        sound = remove_silence(sound, RATE, mid_sil=200, lead_sil=100, trail_sil=200)
        sound = sound[:, : sound.shape[-1] // 960 * 960]
        with torch.inference_mode():
            codes = ears.encode(torch.from_numpy(sound).unsqueeze(0)).audio_codes[0].numpy()
        part = os.path.join(folder, "ref.part%d.npz" % os.getpid())
        np.savez(part, codes=codes.astype(np.int16), text=add_punctuation(said), said=said, seconds=whole)
        os.replace(part, os.path.join(folder, "ref.npz"))


# ---------------------------------------------------------------- The weights
class Loader(threading.Thread):
    """Brings the weights to the card by the driver alone, while torch is still being read from the disk
    (half a second), and gives them to it afterwards"""

    def __init__(self, path):
        super().__init__(daemon=True)
        self.path, self.wrong = path, None
        self.parts = contents(path)
        card = [p for k, p in self.parts.items() if k not in TABLES]
        self.begin, self.end = min(p[1] for p in card), max(p[2] for p in card)
        self.at = ctypes.c_uint64()
        self.start()

    def run(self):
        try:
            self._bring()
        except Exception as error:
            self.wrong = error

    def _bring(self):
        cuda = ctypes.CDLL("libcuda.so.1")

        def do(name, *args):
            if code := getattr(cuda, name)(*args):
                raise OSError("%s: %d" % (name, code))

        context, buffer, size = ctypes.c_void_p(), ctypes.c_void_p(), 16 * 2**20
        do("cuInit", 0)
        do("cuDevicePrimaryCtxRetain", ctypes.byref(context), 0)
        do("cuCtxSetCurrent", context)
        do("cuMemAlloc_v2", ctypes.byref(self.at), ctypes.c_size_t(self.end - self.begin))
        do("cuMemAllocHost_v2", ctypes.byref(buffer), ctypes.c_size_t(size))
        view = memoryview((ctypes.c_char * size).from_address(buffer.value)).cast("B")
        with open(self.path, "rb", buffering=0) as f:
            os.posix_fadvise(f.fileno(), self.begin, self.end - self.begin, os.POSIX_FADV_WILLNEED)
            f.seek(self.begin)
            done = 0
            while done < self.end - self.begin:
                got = f.readinto(view[: min(size, self.end - self.begin - done)])
                if not got:
                    raise OSError("the file of the model is cut short")
                do("cuMemcpyHtoD_v2", ctypes.c_uint64(self.at.value + done), buffer, ctypes.c_size_t(got))
                done += got
        do("cuMemFreeHost", buffer)

    def weights(self, torch):
        """name to weight: on the card as torch has it, the tables where they lie on the disk"""
        self.join()
        if self.wrong:
            raise self.wrong

        class Block:
            __cuda_array_interface__ = {"shape": ((self.end - self.begin) // 2,), "typestr": "<f2", "data": (self.at.value, False), "version": 3}

        block = torch.as_tensor(Block(), device="cuda")
        with open(self.path, "rb") as f:
            disk = mmap.mmap(f.fileno(), 0, prot=mmap.PROT_READ)
        out = {}
        for name, (shape, begin, end) in self.parts.items():
            if name in TABLES:
                out[name] = np.frombuffer(disk, "<f2", (end - begin) // 2, begin).reshape(shape)
            else:
                out[name] = block[(begin - self.begin) // 2 : (end - self.begin) // 2].view(shape)
        return out


# ---------------------------------------------------------------- The model
class Model:
    def __init__(self, path):
        loader = Loader(path)
        # A quarter of a second of reading what no line needs: how torch pretends to do sums
        sys.modules.setdefault("torch._meta_registrations", types.ModuleType("torch._meta_registrations"))
        import torch

        self.torch = torch
        self.weights = w = loader.weights(torch)
        freqs = 1.0 / (1000000 ** (np.arange(0, HEAD, 2, dtype=np.float32) / HEAD))
        turn = np.tile(np.arange(2048, dtype=np.float32)[:, None] * freqs, 2)
        self.cos, self.sin = (torch.from_numpy(t.astype(np.float16)).cuda() for t in (np.cos(turn), np.sin(turn)))
        # The weights of a norm, and none for the opposite (_even)
        once = lambda name: torch.cat((w[name], w[name] * 0))  # noqa: E731
        self.layers = [[(once if n in ("before", "after") else w.get)("%d.%s" % (i, n)) for n in ("before", "look", "even", "out", "after", "gate", "down")] for i in range(LAYERS)]
        self.last = once("last")
        # The decoder divides by these, and some are too small for half precision to divide by
        for name in [n for n in w if n.endswith(".alpha")]:
            alpha = w[name].cpu().numpy().astype(np.float32)
            w[name], w[name + "s"] = (torch.from_numpy(a).cuda() for a in (alpha, 1 / (alpha + 1e-9)))
        # The card learns its orders on two frames of nothing while the words are read: half a second
        # that nobody waits for afterwards
        nothing = np.zeros((CODES, 2), np.int64)
        for learn in (lambda: self._choose(self._card(self._look("sounds", nothing)), self._card(self._look("sounds", nothing))), lambda: self._sing(nothing)):
            threading.Thread(target=learn, daemon=True).start()

    # ------------------------------------------------------------ The language model
    def _even(self, x, weight=None):
        """What the model divides by its size. The card has one order for a norm that also takes off the
        mean: of a row and its opposite the mean is none, so it does the same"""
        torch, wide = self.torch, 2 * x.shape[-1]
        return torch.nn.functional.layer_norm(torch.cat((x, x * -1), -1), (wide,), weight, None, 1e-6)[..., : x.shape[-1]]

    def _think(self, x):
        """(frames, 1024) to (frames, 1024): 28 layers in which every frame looks at every other"""
        torch, F, n, half = self.torch, self.torch.nn.functional, x.shape[0], HEAD // 2
        cos, sin = self.cos[:n], self.sin[:n]
        for before, look, even, out, after, gate, down in self.layers:
            y = F.linear(self._even(x, before), look).view(n, HEADS + 2 * PAIRS, HEAD)
            # Whoever asks and whoever is asked, turned by where they stand
            q = (self._even(y[:, : HEADS + PAIRS]) * even).transpose(0, 1)
            q = q * cos + torch.cat((q[..., half:] * -1, q[..., :half]), -1) * sin
            k, v = (t.repeat_interleave(HEADS // PAIRS, 0)[None] for t in (q[HEADS:], y[:, HEADS + PAIRS :].transpose(0, 1)))
            y = F.scaled_dot_product_attention(q[None, :HEADS], k, v)[0]
            x = x + F.linear(y.transpose(0, 1).reshape(n, -1), out)
            y, z = F.linear(self._even(x, after), gate).chunk(2, -1)
            x = x + F.linear(F.silu(y) * z, down)
        return self._even(x, self.last)

    def _look(self, table, codes):
        """(8, frames) codes to the sum of their rows, frame by frame"""
        rows = self.weights[table]
        size = len(rows) // CODES
        return sum(rows[i * size + codes[i]].astype(np.float32) for i in range(CODES))

    def _card(self, rows):
        return self.torch.from_numpy(rows).cuda().half()

    def _choose(self, before, line):
        """How sure the model is of its best code for each place of the line, and which that is"""
        torch, F, frames = self.torch, self.torch.nn.functional, line.shape[0]
        with torch.inference_mode():
            told = F.linear(self._think(torch.cat((before, line)))[-frames:], self.weights["heads"])
            free = F.linear(self._think(line), self.weights["heads"])
            sure = torch.log_softmax((told.float() * (1 + GUIDANCE) + free.float() * -GUIDANCE).view(frames, CODES, VOCAB), -1)
            score, best = sure[..., :MASK].max(-1)
            both = torch.cat((score, best.float()), -1).T.cpu().numpy()
        return both[:CODES], both[CODES:].astype(np.int64)

    # ------------------------------------------------------------ The decoder
    def _sing(self, codes):
        """(8, frames) codes to sound. The sums are done in full precision"""
        F, w = self.torch.nn.functional, self.weights
        snake = lambda x, name: x + self.torch.sin(x * w[name + ".alpha"]) ** 2 * w[name + ".alphas"]  # noqa: E731
        conv = lambda x, name, **how: F.conv1d(x, w[name + ".weight"].float(), w[name + ".bias"].float(), **how)  # noqa: E731
        with self.torch.inference_mode():
            x = conv(self.torch.from_numpy(self._look("voice", codes).T[None].copy()).cuda(), "acoustic_decoder.conv1", padding=3)
            for i, stride in enumerate(STRIDES):
                at = "acoustic_decoder.block.%d." % i
                x = F.conv_transpose1d(snake(x, at + "snake1"), w[at + "conv_t1.weight"].float(), w[at + "conv_t1.bias"].float(), stride=stride, padding=math.ceil(stride / 2), output_padding=stride % 2)
                for unit, apart in (("res_unit1", 1), ("res_unit2", 3), ("res_unit3", 9)):
                    y = conv(snake(x, at + unit + ".snake1"), at + unit + ".conv1", dilation=apart, padding=3 * apart)
                    x = x + conv(snake(y, at + unit + ".snake2"), at + unit + ".conv2")
            return conv(snake(x, "acoustic_decoder.snake1"), "acoustic_decoder.conv2", padding=3)[0, 0].cpu().numpy()

    # ------------------------------------------------------------ A line
    def say(self, ids, heard, seconds, seed=0, steps=STEPS):
        """The sound of a line: `ids` are its words with those of the reference before them, `heard`
        the codes of the reference, `seconds` how long it takes"""
        frames = max(1, int(seconds * FRAMES))
        rows, size = self.weights["sounds"], VOCAB
        chance = np.random.default_rng(seed)
        with self.torch.inference_mode():
            known = [self.weights["words"][ids].astype(np.float32)] + ([] if heard is None else [self._look("sounds", heard)])
            before = self._card(np.concatenate(known))
            codes = np.full((CODES, frames), MASK, np.int64)
            line = self._look("sounds", codes)
            nothing = [rows[i * size + MASK].astype(np.float32) for i in range(CODES)]
            marks = [SHIFT * t / (1 + (SHIFT - 1) * t) for t in (s / steps for s in range(steps + 1))]
            left = whole = CODES * frames
            for step in range(steps):
                count = left if step == steps - 1 else min(math.ceil(whole * (marks[step + 1] - marks[step])), left)
                left -= count
                if not count:
                    continue
                score, best = self._choose(before, self._card(line))
                score = (score - LATER * np.arange(CODES)[:, None]) / CHANCE + chance.gumbel(size=score.shape)
                score[codes != MASK] = -np.inf
                chosen = np.zeros(whole, bool)
                chosen[np.argpartition(-score.ravel(), count - 1)[:count]] = True
                # Only what is new is looked up: what the model reads next is what it read, changed there
                for i, places in enumerate(chosen.reshape(CODES, frames)):
                    codes[i, places] = best[i, places]
                    line[places] += rows[i * size + best[i, places]].astype(np.float32) - nothing[i]
        return self._sing(codes)

    def rest(self):
        """Gives back what a line needed beside the weights"""
        self.torch.cuda.empty_cache()


class Words:
    """The words of a line as the model counts them"""

    def __init__(self):
        from tokenizers import Tokenizer

        self.tokens = Tokenizer.from_file(os.path.join(source(), "tokenizer.json"))

    def ids(self, text, before=None):
        said = re.sub(r"\s+", " ", ((before.strip() + " ") if before else "") + text.strip())
        style = ("<|denoise|>" if before else "") + "<|lang_start|>en<|lang_end|><|instruct_start|>None<|instruct_end|>"
        count = lambda t: self.tokens.encode(t, add_special_tokens=False).ids  # noqa: E731
        return count(style) + count("<|text_start|>" + said + "<|text_end|>")
