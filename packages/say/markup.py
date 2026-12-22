# What is only there to be looked at is taken out of a line before it is read (words.py): markup,
# emoji, quotes, brackets, arrows, dashes. A reader says "asterisk asterisk done" and "white heavy
# check mark" otherwise, and runs over a dash or three dots without a breath.
import re
import unicodedata

# One written sign becomes another one, or a rest
SIGNS = {
    "\N{NO-BREAK SPACE}": " ", "\N{GREEK SMALL LETTER MU}": "\N{MICRO SIGN}", "\N{NARROW NO-BREAK SPACE}": " ", "\N{THIN SPACE}": " ",
    "\N{ZERO WIDTH SPACE}": "", "\N{WORD JOINER}": "", "\N{ZERO WIDTH NO-BREAK SPACE}": "", "\N{SOFT HYPHEN}": "",
    "\N{NON-BREAKING HYPHEN}": "-", "\N{MINUS SIGN}": "-", "\N{EM DASH}": "\N{EN DASH}", "\N{HORIZONTAL BAR}": "\N{EN DASH}",
    "\N{LEFT SINGLE QUOTATION MARK}": "'", "\N{RIGHT SINGLE QUOTATION MARK}": "'",
    "\N{SINGLE LOW-9 QUOTATION MARK}": "'", "\N{MODIFIER LETTER APOSTROPHE}": "'",
    "\N{LEFT DOUBLE QUOTATION MARK}": '"', "\N{RIGHT DOUBLE QUOTATION MARK}": '"', "\N{DOUBLE LOW-9 QUOTATION MARK}": '"',
    "\N{LEFT-POINTING DOUBLE ANGLE QUOTATION MARK}": '"', "\N{RIGHT-POINTING DOUBLE ANGLE QUOTATION MARK}": '"',
    "\N{HORIZONTAL ELLIPSIS}": "...", "\N{MULTIPLICATION SIGN}": "x", "\N{ALMOST EQUAL TO}": "~",
    "\N{GREATER-THAN OR EQUAL TO}": ">=", "\N{LESS-THAN OR EQUAL TO}": "<=", "\N{BULLET}": ", ", "\N{MIDDLE DOT}": ", ",
}
DASH = "[-\N{EN DASH}]"
ARROW = "(?:->|=>|[\N{LEFTWARDS ARROW}-\N{LEFT RIGHT OPEN-HEADED ARROW}\N{HEAVY WIDE-HEADED RIGHTWARDS ARROW}-\N{OPEN-OUTLINED RIGHTWARDS ARROW}])"


def blocks(text):
    """The markup of Markdown: what it wraps stays, a block of code goes"""
    text = re.sub(r"```.*?(?:```|\Z)", " ", text, flags=re.S)
    text = re.sub(r"!?\[([^\]\[]*)\]\([^)\s]*\)", r"\1", text)
    text = re.sub(r"</?[A-Za-z][^<>]*>", " ", text)
    lines = []
    for line in text.splitlines():
        line = re.sub(r"^\s*(?:#{1,6}|>|[-*+\N{BULLET}]|\d{1,2}[.)])\s+", "", line).strip()
        line = re.sub(r"^\|(.*)\|$", r"\1", line).replace(" | ", ", ").strip()
        # A line of its own ends like a sentence; the ruler under the head of a table is no line
        if re.search(r"\w", line):
            lines.append(line if re.search(r"[.!?:;,]$", line) else line + "\n")
    text = " ".join(lines).rstrip("\n").replace("\n", ".")
    text = re.sub(r"`([^`]*)`", r"\1", text)
    text = re.sub(r"(\*{1,3}|~~)(?=\S)(.+?)(?<=\S)\1", r"\2", text)
    return re.sub(r"(?<!\w)(_{1,2})(?=\S)(.+?)(?<=\S)\1(?!\w)", r"\2", text)


def pictures(text):
    """An emoji is a small rest where it stands between words, else nothing, and so is one that is typed"""
    text = re.sub(r"(?<!\S)(?:[:;]-?[()DPp]|<3)(?!\w)", " , ", text)
    out = []
    for c in text:
        if c != "°" and (unicodedata.category(c) in ("So", "Sk", "Cs", "Co") and c not in "^`" or c in "\N{VARIATION SELECTOR-16}\N{ZERO WIDTH JOINER}\N{COMBINING ENCLOSING KEYCAP}"):
            out.append(" , ")
        else:
            out.append(c)
    return "".join(out)


def rests(text):
    """Dashes, dots, arrows and brackets as the rest one makes for them"""
    # From here to there, between two names or numbers; else what follows
    text = re.sub(r"(?<=[A-Z0-9])\s*" + ARROW + r"\s*(?=[A-Z0-9])", " to ", text)
    text = re.sub(r"\s*" + ARROW + r"\s*", ", ", text)
    # 45.- is money with nothing after the point; 17:00 - 17:45 is a span; the rest are pauses
    text = re.sub(r"(?<=\d)\." + DASH + r"(?!\d)", "", text)
    text = re.sub(r"(?<=\d)\s*" + DASH + r"\s+(?=\d)|(?<=\d)\s*\N{EN DASH}\s*(?=\d)", "-", text)
    text = re.sub(r"(?<=\b(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun))\s*" + DASH + r"\s*(?=(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b)", " to ", text)
    text = re.sub(r"\s*\N{EN DASH}\s*|\s+--?\s+", ", ", text)
    text = re.sub(r"\.{2,}\s*(?=[!?])", "", text)
    text = re.sub(r"\.{2,}(?=\s+[A-Z\"]|\s*$)", ".", text)
    text = re.sub(r"\.{2,}\s*", ", ", text)
    text = re.sub(r"[!?]*\?[!?]*", "?", text)
    text = re.sub(r"!{2,}", "!", text)
    return re.sub(r"\s*[(\[{]\s*", ", ", re.sub(r"\s*[)\]}]", ",", text))


def tidy(text):
    """What the steps left behind: rests at the ends, two in a row, spaces before a point"""
    text = re.sub(r"\s+", " ", text)
    text = re.sub(r"\s+([,.;:!?])", r"\1", text)
    text = re.sub(r"[,;:]+(?=[.!?])|(?<=[.!?,;:]),+", "", text)
    text = re.sub(r"(?<=[,;:!?])(?=[^\s,;:!?.])", " ", text)
    text = re.sub(r"^[\s,.;:]+|[\s,;:]+$", "", text)
    if text and text[-1] not in ".!?":
        text += "."
    return re.sub(r"(?:^|(?<=[.!?] ))[a-z]", lambda m: m[0].upper(), text)


def plain(text):
    text = unicodedata.normalize("NFC", text)
    text = "".join(SIGNS.get(c, c) for c in text)
    return rests(pictures(blocks(text)))
