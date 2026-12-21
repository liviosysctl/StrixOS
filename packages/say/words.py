# words.py TEXT: what is written becomes what is said. A reader makes a guess at everything
# that is not a word, and guesses differently each time: the name of a machine, the key of a
# ticket, a time, a size. Here each of them is put into words before the reader sees it, so
# that DEG-CI-01 is "Deg, C, I, zero one" in every voice. What is shown on the sheet stays as it
# is written; only the voice gets this.
#
# words.py --check runs the examples below and fails when one of them comes out differently.
import re, sys

ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = "twenty thirty forty fifty".split()
# What the keys of the lab stand for (the stores of the assistant)
KEYS = {"INC": "incident", "TODO": "to-do", "AST": "asset", "DOC": "document", "CHG": "change", "NOTE": "note"}
# Parts of a machine's name that are said as a word although they do not look like one
SAID = {"APP": "app", "PRO": "pro"}
SIZES = {"K": "kilobyte", "M": "megabyte", "G": "gigabyte", "T": "terabyte"}
NAMES = {"GLaDOS": "Glados", "StrixOS": "Strix O S", "StrixLAB": "Strix Lab", "StrixApp": "Strix App"}


def number(n):
    """0 to 59 in words"""
    if n < 20:
        return ONES[n]
    return TENS[n // 10 - 2] + ("" if n % 10 == 0 else "-" + ONES[n % 10])


def spelled(digits):
    return " ".join(ONES[int(d)] for d in digits)


def part(text):
    """One part of a machine's name: digits one by one, a word where it reads as one, else letters"""
    if text.isdigit():
        return spelled(text)
    if text in SAID:
        return SAID[text]
    if re.fullmatch(r"[B-DF-HJ-NP-TV-Z][AEIOU][B-DF-HJ-NP-TV-Z]", text):
        return text.capitalize()
    return ", ".join(text)


def machine(m):
    # A short rest between its parts and between letters: said in one breath, the letters run
    # into each other in the quick voices
    return ", ".join(part(p) for p in m[0].split("-"))


def key(m):
    return (KEYS[m[1]] if m[1] in KEYS else " ".join(m[1])) + " " + m[2]


def clock(m):
    hour, minute = int(m[1]), int(m[2])
    if hour > 23 or minute > 59:
        return m[0]
    if minute == 0:
        return number(hour) + " o'clock"
    return number(hour) + (" oh " + ONES[minute] if minute < 10 else " " + number(minute))


def size(m):
    return m[1] + " " + SIZES[m[2]] + ("" if m[1] == "1" else "s")


def speakable(text):
    for written, said in NAMES.items():
        text = re.sub(r"\b" + written + r"\b", said, text)
    # A machine: letters, more letters or digits, and a number of two digits, with hyphens
    text = re.sub(r"\b[A-Z]{2,5}(?:-[A-Z0-9]{1,5})+-\d{2}\b", machine, text)
    # A key: letters, a hyphen, a number
    text = re.sub(r"\b([A-Z]{2,5})-(\d{1,6})\b", key, text)
    # An address: its four numbers with the dots said
    text = re.sub(r"\b(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})\b", lambda m: " dot ".join(m.groups()), text)
    text = re.sub(r"\b(\d{1,2}):(\d{2})\b", clock, text)
    text = re.sub(r"\b(\d+(?:\.\d+)?)\s?([KMGT])i?B\b", size, text)
    text = re.sub(r"(\d)\s?%", r"\1 percent", text)
    return text


CHECKS = [
    ("DEG-CI-01 does not answer the hub.", "Deg, C, I, zero one does not answer the hub."),
    ("INC-4. DEG-CI-01 is down.", "incident 4. Deg, C, I, zero one is down."),
    ("The backup of DEG-DOC-01 ran through, 3.1 GiB, in four minutes.", "The backup of Deg, Doc, zero one ran through, 3.1 gigabytes, in four minutes."),
    ("No answer since 09:02. Last build ran 08:57.", "No answer since nine oh two. Last build ran eight fifty-seven."),
    ("Dinner with Mara at 19:30, class at 13:00.", "Dinner with Mara at nineteen thirty, class at thirteen o'clock."),
    ("The disk of DEG-PC-01 is 91 % full, 1 GiB is left.", "The disk of Deg, P, C, zero one is 91 percent full, 1 gigabyte is left."),
    ("DEG-HV-02 and DEG-APP-01 run; TODO-21 is due.", "Deg, H, V, zero two and Deg, app, zero one run; to-do 21 is due."),
    ("Ask GLaDOS about 172.16.1.19.", "Ask Glados about 172 dot 16 dot 1 dot 19."),
    ("Nothing to change here: a well-known 5-minute job.", "Nothing to change here: a well-known 5-minute job."),
]

if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        wrong = [(a, speakable(a), b) for a, b in CHECKS if speakable(a) != b]
        for written, got, wanted in wrong:
            print("%s\n  got    %s\n  wanted %s" % (written, got, wanted), file=sys.stderr)
        sys.exit(1 if wrong else 0)
    if len(sys.argv) != 2:
        sys.exit(64)
    print(speakable(sys.argv[1]))
