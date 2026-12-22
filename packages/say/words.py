# words.py TEXT: what is written becomes what is said. A reader makes a guess at everything
# that is not a word, and guesses differently each time: the name of a machine, the key of a
# ticket, a time, a size. Here each of them is put into words before the reader sees it, so
# that DEG-CI-01 is "Deg, C, I, zero one" in every voice. What is shown on the sheet stays as it
# is written; only the voice gets this.
#
# In this order: markup and signs (markup.py), names, what holds dots and slashes (links, paths,
# addresses, versions), days and times, sizes and units, and last every number that is left
# (figures.py). A German title inside an English line stays as it is written: putting it into the
# sounds an English reader knows made it harder to understand, not easier (measured: 0.77 of a
# title came through as written, 0.68 as sounds).
#
# words.py --check FILE reads lines and how they are to be said (tests/say.tsv) and fails when
# one comes out differently.
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import figures as fig  # noqa: E402
import markup  # noqa: E402

# What the keys of the lab stand for (the stores of the assistant)
KEYS = {"INC": "incident", "TODO": "to-do", "TKT": "ticket", "EVT": "event", "AST": "asset", "DOC": "document", "CHG": "change", "NOTE": "note"}
# Parts of a machine's name that are said as a word although they do not look like one
SAID = {"APP": "app", "PRO": "pro"}
NAMES = {
    "GLaDOS": "Glados", "StrixOS": "Strix O S", "StrixLAB": "Strix Lab", "StrixApp": "Strix App", "NixOS": "Nix O S",
    "Forgejo": "Forjayo", "nginx": "engine X", "systemd": "system D", "localhost": "local host", "README": "read me",
}
# Abbreviations both readers spell by themselves, and those said as a word. Every other word in
# capitals is somebody shouting ("FIX IT"), and is read as the word it is: as "I T" it was not
SPELLED = set("AI API ACL AP CI CD CLI CPU EU GPU GUI ID IO IP OS PIN UI UK URL USA USB UX KI AMD ADHD FAQ IMAP DIY AWS UDP".split())
SPOKEN = set("ACME ARM BIOS ISO JSON LAN LED MAC NAS NASA OLED RAID RAM ROM SIM SMART TOML UEFI EFI VLAN WAN WLAN YAML".split())
# These a reader takes for a word
LETTERS = set("EVT OCI OCR OIDC SSO TOTP UPS URI IOT".split())
NOISES = {"grr": "gur", "brr": "burr", "pff": "puff", "pfft": "puff", "tsk": "tisk", "psst": "pst", "shh": "shush"}
SHORT = {
    "e.g.": "for example", "i.e.": "that is", "etc.": "et cetera", "vs.": "versus", "approx.": "about", "incl.": "including",
    "Dr.": "Doctor", "w/o": "without", "w/": "with ", "C#": "C sharp",
}
FOLDERS = {"nixos": "Nix O S", "etc": "etsy", "usr": "user", "src": "source", "tmp": "temp", "~": "home"}
ENDINGS = {"yml": "Y M L", "yaml": "yaml", "md": "M D", "txt": "text", "sh": "S H", "py": "P Y", "rs": "R S", "js": "J S", "ts": "T S", "wav": "wave", "json": "jason", "gz": "G Z", "db": "D B"}
FILES = r"nix|conf|config|cfg|ini|env|lock|log|service|timer|socket|target|mount|iso|img|tar|zip|toml|onnx|key|pem|local|bak|" + "|".join(ENDINGS) + "|pdf|png|jpg|jpeg|svg|csv|html|css|qml|xml|sql|mp3|mp4|mkv|deb|rpm|apk|exe"
DOMAINS = {"ch": "C H", "de": "D E", "at": "A T", "io": "I O", "eu": "E U", "ai": "A I", "me": "me", "com": "com", "org": "org", "net": "net", "dev": "dev", "app": "app", "lan": "lan", "home": "home", "internal": "internal", "arpa": "arpa"}

UNITS = {
    "ms": "millisecond", "µs": "microsecond", "s": "second", "sec": "second", "min": "minute", "h": "hour", "hrs": "hour", "d": "day",
    "W": "watt", "kW": "kilowatt", "Wh": "watt hour", "kWh": "kilowatt hour", "V": "volt", "MHz": "megahertz", "GHz": "gigahertz", "kHz": "kilohertz", "Hz": "hertz",
    "km": "kilometer", "m": "meter", "cm": "centimeter", "mm": "millimeter", "kg": "kilogram", "g": "gram", "dB": "decibel", "px": "pixel",
    "rpm": "R P M", "RPM": "R P M", "fps": "frames per second", "FPS": "frames per second", "°C": "degree", "° C": "degree", "°F": "degree Fahrenheit", "°": "degree", "B": "byte",
}
SCALE = {"K": "kilo", "k": "kilo", "M": "mega", "G": "giga", "T": "tera", "P": "peta"}
PER = {"s": "second", "min": "minute", "h": "hour", "d": "day", "day": "day", "month": "month", "year": "year"}
MONEY = {"CHF": "franc", "Fr.": "franc", "EUR": "euro", "€": "euro", "USD": "dollar", "$": "dollar", "£": "pound"}
MONTH = {m[:3]: n + 1 for n, m in enumerate(fig.MONTHS)} | {"M\u00e4r": 3, "Mai": 5, "Okt": 10, "Dez": 12}
WEEKDAY = {"Mon": "Monday", "Tue": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday", "Fri": "Friday", "Sat": "Saturday", "Sun": "Sunday"}

NUMBER = r"\d{1,3}(?:[,']\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?"
MONTHLY = r"(Jan|Feb|Mar|M\u00e4r|Apr|May|Mai|Jun|Jul|Aug|Sep|Oct|Okt|Nov|Dec|Dez)(?:uary|ruary|uar|ruar|ch|z|il|e|i|y|ust|tember|t|ober|ember)?"


def many(count, name):
    """1 gigabyte, 3.1 gigabytes; what is no plain noun stays as it is"""
    if count == "1" or name in ("megahertz", "gigahertz", "kilohertz", "hertz", "R P M", "frames per second"):
        return name
    head, _, tail = name.partition(" ") if name.startswith("degree") else (name, "", "")
    return head + "s" + (" " + tail if tail else "")


def spell(text):
    return " ".join(fig.ONES[int(c)] if c.isdigit() else c.upper() for c in text)


# ---------------------------------------------------------------- Names, keys, abbreviations
def part(text):
    """One part of a machine's name: digits one by one, a word where it reads as one, else letters"""
    text = text.upper()
    if text.isdigit():
        return fig.digits(text)
    if text in SAID:
        return SAID[text]
    if re.fullmatch(r"[B-DF-HJ-NP-TV-Z][AEIOU][B-DF-HJ-NP-TV-Z]", text):
        return text.capitalize()
    return ", ".join(text)


def names(text):
    text = re.sub(r"(?<![/\w])([A-Z]{2,}(?:-\d+)?)/(?=[A-Z]{2,})", r"\1, ", text)
    for written, said in SHORT.items():
        text = re.sub(r"(?<![\w.])" + re.escape(written) + r"(?!\w)" if written[-1] != "/" else r"\bw/(?=\s?\w)", said, text)
    for written, said in NAMES.items():
        text = re.sub(r"\b" + written + r"(?![\w/]|\.\w)", said, text)
    text = re.sub(r"\bCVE-(\d{4})-(\d+)\b", lambda m: "C V E " + fig.year(int(m[1])) + ", " + fig.digits(m[2]), text)
    # A machine: letters, more letters or digits, and a number of two digits, with hyphens. A
    # short rest between its parts and between letters: said in one breath, the letters run
    # into each other in the quick voices
    text = re.sub(r"\b(?:[A-Z]{2,5}|deg)(?:-[A-Za-z0-9]{1,5})+-\d{2}\b", lambda m: ", ".join(part(p) for p in m[0].split("-")), text)
    # A key: letters, a hyphen, a number
    return re.sub(r"\b([A-Z]{2,5})-(\d{1,6})\b", lambda m: (KEYS.get(m[1]) or " ".join(m[1])) + " " + fig.cardinal(int(m[2])), text)


def shout(m):
    word, plural = m[1], m[2]
    # The country, unless somebody shouts "TELL US"
    if word == "US" and not re.search(r"[A-Z]{2,}\W+$", m.string[: m.start()]):
        return "U S"
    # "VMs", "PRs": the readers drop the s of it
    if plural:
        return " ".join(word) + "'s" if word in SPELLED | LETTERS or not re.search(r"[AEIOUY]", word) else word + "s"
    if word in LETTERS:
        return " ".join(word)
    if word in SPELLED | SPOKEN or not re.search(r"[AEIOUY]", word):
        return word
    return "okay" if word == "OK" else word.lower()


def voices(text):
    """Somebody shouts, growls or draws a word out"""
    text = re.sub(r"\b[A-Za-z]*([A-Za-z])\1{2,}[A-Za-z]*\b", lambda m: re.sub(r"([A-Za-z])\1{2,}", lambda n: n[1] * (2 if n[1].lower() in "rfmhst" else 1), m[0]), text)
    text = re.sub(r"\b(?:" + "|".join(NOISES) + r")\b", lambda m: NOISES[m[0].lower()], text, flags=re.I)
    return re.sub(r"\b([A-Z]{2,})(s)?\b", shout, text)


# ---------------------------------------------------------------- What holds dots and slashes
def dotted(text):
    """strixlab.ch, error.log: the dots said, the last part as one says it"""
    parts = re.split(r"\.", text)
    last = parts[-1].lower()
    said = ENDINGS.get(last) or DOMAINS.get(last) or (" ".join(last.upper()) if len(last) <= 4 and last in "pdf png jpg svg csv html css qml xml sql mkv deb rpm apk mp3 mp4 exe db".split() else last)
    said = re.sub(r"([A-Z]) (\d)", lambda m: m[1] + " " + fig.ONES[int(m[2])], said)
    return " dot ".join([p.replace("-", " ").replace("_", " ") for p in parts[:-1]] + [said]).strip()


def path(m):
    parts = [p for p in m[0].strip("/").split("/") if p not in ("", ".", "..")]
    # A short rest between its parts, as between those of a machine's name
    return ", ".join(FOLDERS.get(p, dotted(p) if "." in p else p.replace("-", " ").replace("_", " ")) for p in parts)


def address(m):
    if any(int(n) > 255 for n in m.group(1, 2, 3, 4)):
        return m[0]
    said = " dot ".join(fig.pairs(n) for n in m.group(1, 2, 3, 4))
    return said + (" slash " + fig.cardinal(int(m[5])) if m[5] else "") + (", port " + fig.pairs(m[6]) if m[6] else "")


def release(m):
    before = "" if re.search(r"\b(?:version|release)\s$", m.string[: m.start()], re.I) else "version "
    return before + fig.version(m[1]) + (" " + m[2] + (" " + fig.cardinal(int(m[3])) if m[3] else "") if m[2] else "")


def places(text):
    # A link: the machine it leads to is enough for the ear
    text = re.sub(r"\bhttps?://(?:[^\s/@]*@)?([\w.-]*\w)(?::(\d+))?(?:/[^\s,;!?)]*[\w/])?", lambda m: m[1] + (" port " + m[2] if m[2] else ""), text)
    text = re.sub(r"(?<![\w.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?:/(\d{1,2}))?(?::(\d{2,5}))?(?![\w]|\.\d)", address, text)
    text = re.sub(r"\b[0-9a-f]{2}(?::[0-9a-f]{2}){5}\b", lambda m: "the hardware address ending in " + spell(m[0][-2:]), text, flags=re.I)
    text = re.sub(r"(?<![\w:])(?:[0-9a-f]{0,4}:){2,7}[0-9a-f]{0,4}(?:/\d+)?(?![\w:])", lambda m: "an I P address of version six" if re.search(r"[a-f]|::", m[0], re.I) and len(m[0]) > 4 else m[0], text, flags=re.I)
    text = re.sub(r"\b([\w.+-]+)@((?:[\w-]+\.)+[a-z]{2,})\b", lambda m: m[1].replace(".", " dot ") + " at " + dotted(m[2]), text)
    # A path has a second part, or begins at home; "on/off" and "3/5" are none
    text = re.sub(r"(?<![\w.])(?:~|\.{1,2})?/[\w@+.-]*\w(?:/[\w@+.-]*\w)*/?|(?<![\w/])~/", path, text)
    text = re.sub(r"\b[a-z_][\w-]*(?:\.[\w-]+)*\.(?:" + FILES + r")\b(?!\.\w)", lambda m: dotted(m[0]), text, flags=re.I)
    text = re.sub(r"\b(?:[a-z0-9-]+\.)+(?:" + "|".join(DOMAINS) + r")\b", lambda m: dotted(m[0]), text)
    text = re.sub(r"(?<=[A-Za-z0-9])_+(?=[A-Za-z0-9])", " ", text)
    text = re.sub(r"(?<!\S)/(?=[\s,;:]|$)", "the root", text)
    # The revision of a deploy; a long key says nothing to the ear but its end
    text = re.sub(r"\b(?:sha256[:-])?(?=[0-9a-f]*\d)(?=[0-9a-f]*[a-f])[0-9a-f]{12,}\b", lambda m: "a key ending in " + spell(m[0][-4:]), text)
    text = re.sub(r"\b(?=[0-9a-f]*\d)(?=[0-9a-f]*[a-f])[0-9a-f]{7,11}\b", lambda m: spell(m[0]), text)
    text = re.sub(r"\bv(\d+(?:\.\d+)*)(?:-?(alpha|beta|rc|dev)\.?(\d+)?)?\b", release, text)
    text = re.sub(r"(?<=\d)-(alpha|beta|rc|dev)\.?(\d+)?\b", lambda m: " " + m[1] + (" " + m[2] if m[2] else ""), text)
    text = re.sub(r"\b\d+(?:\.\d+){2,}\b(?!\.\d)(?!\.? \w*(?:day|time))", lambda m: m[0] if day_of(m[0]) else fig.version(m[0]), text)
    # A release of something: "Linux 6.12", "version 1.2", and those of NixOS wherever they stand
    text = re.sub(r"\b((?:[Vv]ersion|[Rr]elease|Linux|[Kk]ernel|Nix(?: O S)?|Python|Qt|Hyprland|Quickshell|Incus|Rust|Node|Postgres|PostgreSQL)\s)(\d+(?:\.\d+)+)", lambda m: m[1] + fig.version(m[2]), text)
    return re.sub(r"(?<![\d.])2\d\.(?:05|11)(?![\d]|\.\d|\.(?= [a-z]))", lambda m: fig.version(m[0]), text)


# ---------------------------------------------------------------- Days and times
def day_of(text):
    m = re.fullmatch(r"(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})", text)
    return fig.date(int(m[1]), int(m[2]), int(m[3])) if m else None


def with_the(m, said):
    """"the" once, whether it was written or not"""
    return said[4:] if said and re.search(r"\bthe\s$", m.string[: m.start()], re.I) else said


def stamp(m):
    said = with_the(m, fig.date(int(m[3]), int(m[2]), int(m[1])))
    if not said:
        return m[0]
    return said + (", " + fig.clock(int(m[4]), int(m[5])) + ("," if re.match(r"\s\w", m.string[m.end() :]) else "") if m[4] and fig.clock(int(m[4]), int(m[5])) else "")


def swiss(m):
    said = with_the(m, fig.date(int(m[1]), int(m[2]), int(m[3]) if m[3] else None))
    if not said:
        return m[0]
    # The last dot of 18.12. may also end the sentence
    return said + ("." if not m[3] and re.match(r"\s*$|\s+[A-Z\"]", m.string[m.end() :]) else "")


def times(text):
    text = re.sub(r"\b(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::\d{2}(?:\.\d+)?)?(?:Z|\s?[+-]\d{2}:?\d{2})?)?(?![\w-])", stamp, text)
    text = re.sub(r"\b(\d{1,2})\.\s?(\d{1,2})\.\s?((?:19|20)\d{2})\b|(?<![\d.])(\d{1,2})\.(\d{1,2})\.(\d{2})(?![\d.])", lambda m: swiss(m) if m[1] else (day_of(m[0]) or m[0]), text)
    text = re.sub(r"(?:(?<=\bon )|(?<=\bby )|(?<=\bdue )|(?<=\bthe )|(?<=\buntil )|(?<=\bsince )|(?<=\bbefore )|(?<=\bafter )|(?<=\bfrom )|(?<=\bof )|(?<=\bto )|(?<![\d.])(?=(?:0\d|\d{1,2}\.0\d|\d{1,2}\.\d{1,2}\. [a-z])))(\d{1,2})\.(\d{1,2})\.()(?!\d)", swiss, text)
    # Dec 24, December 24th, 2026; 24 Dec, 24. December
    text = re.sub(r"\b" + MONTHLY + r"\.?\s(\d{1,2})(?:st|nd|rd|th)?\b(?![:.]\d|\s?%)(?:,?\s((?:19|20)\d{2})\b)?", lambda m: fig.MONTHS[MONTH[m[1]] - 1] + " the " + fig.ordinal(int(m[2])) + (" " + fig.year(int(m[3])) if m[3] else ""), text)
    text = re.sub(r"(?<![\d.:])(\d{1,2})(?:st|nd|rd|th|\.)?\s(?:of\s)?" + MONTHLY + r"\b\.?(?:\s((?:19|20)\d{2})\b)?", lambda m: with_the(m, fig.date(int(m[1]), MONTH[m[2]], int(m[3]) if m[3] else None)) or m[0], text)
    text = re.sub(r"\b(" + "|".join(WEEKDAY) + r")\b\.?(?=,?\s(?:the\s|\d))", lambda m: WEEKDAY[m[1]], text)
    text = re.sub(r"(?<=\d)\s?-\s?(?=\d{1,2}:\d{2})", " to ", text)

    def at(m):
        said = fig.clock(int(m[1]), int(m[2]))
        return m[0] if said is None else said.replace(" o'clock" if m[3] else "\n", "") + (" " + " ".join(m[3].upper()) if m[3] else "")

    text = re.sub(r"\b(\d{1,2}):(\d{2})(?::\d{2})?(?:\s?(am|pm)|\s?(?:Uhr|h))?\b(?!:)", at, text)
    text = re.sub(r"\b(in|since|of|until|from|by|[Yy]ear|before|after|for|early|late)\s((?:19|20)\d{2})\b(?!\s?(?:%|[KMGT]i?B|(?!is|was|has|as|this|its)[a-z]+s\b))", lambda m: m[1] + " " + fig.year(int(m[2])), text)
    return text


# ---------------------------------------------------------------- How much
def money(m):
    sign, number = (m[1], m[2]) if m[1] else (m[4], m[3])
    whole, _, rest = re.sub(r"[,']", "", number).partition(".")
    # "ninety, and three days late" is not ninety-three
    rest = " " + fig.cardinal(int(rest)) + ("," if m.string.startswith(" and", m.end()) else "") if rest.strip("0") else ""
    return fig.cardinal(int(whole)) + " " + many(whole, MONEY[sign]) + rest


def measure(m):
    count, scale, thing, unit, per = m[1], m[2], m[3], m[4], m[5]
    name = SCALE[scale] + ("byte" if thing.endswith("B") else "bit") if scale else UNITS[unit]
    if thing and thing.endswith("ps"):
        per = "s"
    return " " + fig.amount(count) + " " + many(count, name) + (" per " + PER[per] if per else "")


def sizes(text):
    # A telephone number, digit by digit in its groups
    text = re.sub(r"(?<!\w)(\+?)((?:\d{2,4} ){2,}\d{2,4})\b", lambda m: ("plus " if m[1] else "") + ", ".join(fig.digits(g) for g in m[2].split()), text)
    # 3,1 GiB is three point one, 1,204 files are a thousand
    text = re.sub(r"\b(\d+),(\d{1,2})(?=\s?(?:%|[KMGTk]?i?B\b|°|CHF|kWh?\b))", r"\1.\2", text)
    amounts = r"(\d{1,3}(?:[,']\d{3})*(?:\.\d{2})?|\d+(?:\.\d{2})?)\b"
    text = re.sub(r"(?:(CHF|Fr\.|EUR|USD|[€$£])\s?" + amounts + r"|\b" + amounts + r"\s?(CHF|Fr\.|EUR|USD|[€$£]))(?!\w)", money, text)
    # 1h 12m, 45m: here m is a minute, not a meter
    text = re.sub(r"(?<=\d)m(?=\s?\d+s\b)|(?<=\dh)(\s?\d+)m\b|\b(\d+)m\b(?!\s?(?:long|high|wide|away))", lambda m: (m[1] or m[2] or "") + "min", text)
    text = re.sub(r"(?<=\d(?:h|d))(?=\d)|(?<=\dmin)(?=\d)", " ", text)
    signs = [(r">=\s?(?=\d)", "at least "), (r"<=\s?(?=\d)", "at most "), (r">\s?(?=\d)", "over "), (r"<\s?(?=\d)", "under "), (r"~\s?(?=\d)", "about "), (r"(?<![\w.)])-(?=\d)", "minus "), (r"(?<![\w.)+])\+(?=\d)", "plus "), (r"\s?\+/?-\s?(?=\d)|±\s?", " plus or minus "), (r"#(?=\d)", "number "), (r"\bN[or]\.\s?(?=\d)", "number ")]
    for sign, said in signs:
        text = re.sub(sign, said, text)
    text = re.sub(r"(?<![\w.])(" + NUMBER + r")\s?%", lambda m: fig.amount(m[1]) + " percent", text)
    text = re.sub(r"(?<![\w.])(" + NUMBER + r")\s?x(?=\s|$|[,.!?])", lambda m: fig.amount(m[1]) + " times", text)
    units = "|".join(sorted((re.escape(u) for u in UNITS), key=len, reverse=True))
    return re.sub(r"(?<![\w.,])\s?(" + NUMBER + r")[\s-]?(?:([KkMGTP])(i?Bs?|i?B|bits?|bps|b)|(" + units + r"))(?:/(s|min|h|d|day|month|year))?(?![\w°]|/\w)", measure, text)


def numbers(text):
    """Every number that is left"""
    text = re.sub(r"\b24/7\b", "twenty-four seven", text)
    text = re.sub(r"(?<![\w./])(\d+)/(\d+)(?![\w/]|\.\d)", lambda m: fig.cardinal(int(m[1])) + (" of " if int(m[1]) <= int(m[2]) else " slash ") + fig.cardinal(int(m[2])), text)
    text = re.sub(r"\b(\d+)(?:st|nd|rd|th)\b", lambda m: fig.ordinal(int(m[1])), text)
    text = re.sub(r"(?<![\w.])(\d+)\s?-\s?(\d+)(?![\w-]|\.\d)", lambda m: fig.cardinal(int(m[1])) + " to " + fig.cardinal(int(m[2])), text)
    # What a server answered, and where: a name rather than an amount
    text = re.sub(r"\b((?:[Pp]orts?|[Ss]tatus|[Cc]ode|[Ee]rror|HTTP|HTTPS|says|answers|answered|returned|returns)(?:\s(?:with|a|an|code|status))?\s)([1-9]\d{2,3})\b(?![,'.]\d)(?!\s(?:times|errors|files|requests))", lambda m: m[1] + fig.pairs(m[2]), text)
    text = re.sub(r"(?<![\w.])(" + NUMBER + r")(?![\d])", lambda m: fig.digits(m[1]) if m[1].isdigit() and len(m[1]) > 9 else fig.amount(m[1]), text)
    # A digit inside a word: "G6", "mp3"
    return re.sub(r"(?<=[A-Za-z])(\d+)|(\d+)(?=[A-Za-z])", lambda m: " " + fig.amount(m[1]) if m[1] else fig.amount(m[2]) + " ", text)


def speakable(text):
    text = markup.plain(text)
    for step in (names, places, times, sizes, numbers):
        text = step(text)
    text = re.sub(r"\s?&\s?", " and ", text)
    text = re.sub(r"(?<=\w)\s\+\s(?=\w)", " plus ", text)
    text = re.sub(r"(?<=\w)\s=\s(?=\w)", " is ", text)
    # on/off, I/O: both in one breath; TCP/UDP: one after the other
    text = re.sub(r"(?<=[a-z])/(?=[a-z])|(?<=\b[A-Z])/(?=[A-Z]\b)", " ", text)
    text = re.sub(r"(?<=[A-Za-z])/(?=[A-Za-z])", ", ", text)
    text = voices(text)
    text = re.sub(r"\"|(?<!\w)'|'(?!\w)(?<!s')", "", text)
    text = re.sub(r"[*_`^~|\\<>#=@{}]+", " ", text)
    return markup.tidy(text)


def check(file):
    wrong = 0
    for row in open(file, encoding="utf-8"):
        if not row.strip() or row.startswith("# "):
            continue
        written, wanted = row.rstrip("\n").split("\t")
        written = written.replace("\\n", "\n")
        if speakable(written) != wanted:
            wrong += 1
            print("%s\n  got    %s\n  wanted %s" % (written, speakable(written), wanted), file=sys.stderr)
    return 1 if wrong else 0


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        sys.exit(check(sys.argv[2]))
    if len(sys.argv) != 2:
        sys.exit(64)
    print(speakable(sys.argv[1]))
