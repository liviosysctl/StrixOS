# Days and times in words, for words.py: 2026-12-21 03:00, 18.12., Dec 24, Mon 14:00, 1:12:45, Q4 2026.
# Days are written here the Swiss way, day before month, and the clock has 24 hours.
import re

import figures as fig

MONTH = {m[:3]: n + 1 for n, m in enumerate(fig.MONTHS)} | {"M\u00e4r": 3, "Mai": 5, "Okt": 10, "Dez": 12}
WEEKDAY = {"Mon": "Monday", "Tue": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday", "Fri": "Friday", "Sat": "Saturday", "Sun": "Sunday"}
MONTHLY = r"(Jan|Feb|Mar|M\u00e4r|Apr|May|Mai|Jun|Jul|Aug|Sep|Oct|Okt|Nov|Dec|Dez)(?:uary|ruary|uar|ruar|ch|z|il|e|i|y|ust|tember|t|ober|ember)?"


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
    week = "|".join(WEEKDAY)
    text = re.sub(r"\b(" + week + r") to (" + week + r")\b\.?", lambda m: WEEKDAY[m[1]] + " to " + WEEKDAY[m[2]], text)
    text = re.sub(r"\b(" + week + r")\b\.?(?=,?\s(?:the\s|\d))", lambda m: WEEKDAY[m[1]], text)
    text = re.sub(r"(?<=\d)\s?-\s?(?=\d{1,2}:\d{2})", " to ", text)
    # 1:12:45 is how long something took; a time of day has two digits, or stands after another word
    text = re.sub(r"\b((?:in|after|took|for|takes|of) )(\d):(\d{2}):(\d{2})\b", lambda m: m[1] + "%sh %dmin %ds" % (m[2], int(m[3]), int(m[4])), text)

    def at(m):
        said = fig.clock(int(m[1]), int(m[2]))
        return m[0] if said is None else said.replace(" o'clock" if m[3] else "\n", "") + (" " + " ".join(m[3].upper()) if m[3] else "")

    text = re.sub(r"\b(\d{1,2}):(\d{2})(?::\d{2})?(?:\s?(am|pm)|\s?(?:Uhr|h))?\b(?!:)", at, text)
    text = re.sub(r"\b(\d{1,2})\s?([ap])\.?m\b\.?", lambda m: fig.cardinal(int(m[1])) + " " + m[2].upper() + " M", text)
    # "Q4 2026", "Steuererklärung 2025", and after the words that go with a year
    text = re.sub(r"\b(in|since|of|until|from|by|[Yy]ear|before|after|for|early|late|Q[1-4]|[A-ZÄÖÜ][a-zäöüß]{3,}(?=\s20[0-3]\d))\s((?:19|20)\d{2})\b(?!\s?(?:%|[KMGT]i?B|(?!is|was|has|as|this|its)[a-z]+s\b))", lambda m: m[1] + " " + fig.year(int(m[2])), text)
    return text
