# Numbers in words, for words.py. The readers guess at digits, and each guesses differently: 172 in
# an address, 05 in a release, 1300 on a clock. Here every number is said the way somebody would
# read it out who knows what it stands for.

ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = "twenty thirty forty fifty sixty seventy eighty ninety".split()
SCALES = [(10**12, "trillion"), (10**9, "billion"), (10**6, "million"), (1000, "thousand"), (100, "hundred")]
UNEVEN = {"one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth", "twelve": "twelfth"}
MONTHS = "January February March April May June July August September October November December".split()


def cardinal(n):
    """204: two hundred four"""
    for scale, name in SCALES:
        if n >= scale:
            rest = n % scale
            return cardinal(n // scale) + " " + name + (" " + cardinal(rest) if rest else "")
    if n < 20:
        return ONES[n]
    return TENS[n // 10 - 2] + ("" if n % 10 == 0 else "-" + ONES[n % 10])


def ordinal(n):
    """24: twenty-fourth"""
    said = cardinal(n)
    cut = max(said.rfind(" "), said.rfind("-")) + 1
    last = said[cut:]
    if last in UNEVEN:
        return said[:cut] + UNEVEN[last]
    return said[:cut] + (last[:-1] + "ieth" if last.endswith("y") else last + "th")


def digits(text):
    """007: zero zero seven"""
    return " ".join(ONES[int(d)] for d in text)


def pairs(text):
    """How a number is said that only names something, by its tens: 172 one seventy-two, 105 one oh
    five, 8443 eighty-four forty-three, 503 five oh three"""
    if len(text) > 4 or (len(text) > 1 and text[0] == "0"):
        return digits(text)
    n = int(text)
    if n < 100 or n % 1000 == 0:
        return cardinal(n)
    high, low = divmod(n, 100)
    return cardinal(high) + " " + ("hundred" if low == 0 else "oh " + ONES[low] if low < 10 else cardinal(low))


def year(n):
    """2026: twenty twenty-six"""
    if n % 1000 < 10:
        return cardinal(n)
    return pairs(str(n))


def amount(text):
    """1,204 or 3.1 or 0.75, with the point said and what follows it digit by digit"""
    whole, _, rest = text.partition(".")
    whole = "".join(c for c in whole if c.isdigit())
    said = digits(whole) if len(whole) > 1 and whole[0] == "0" else cardinal(int(whole or "0"))
    return said + (" point " + digits(rest) if rest else "")


def version(text):
    """0.12.0: zero point twelve point zero; 26.05: twenty-six point oh five"""
    return " point ".join("oh " + digits(p[1:]) if len(p) > 1 and p[0] == "0" else cardinal(int(p)) for p in text.split("."))


def clock(hour, minute):
    """A time on the clock of 24 hours; None when it is none"""
    if hour > 24 or minute > 59 or (hour == 24 and minute):
        return None
    if hour == 0 and minute:
        # "zero thirty" was heard as thirty
        return "half past midnight" if minute == 30 else cardinal(minute) + (" minute" if minute == 1 else " minutes") + " past midnight"
    if minute == 0:
        return "midnight" if hour in (0, 24) else cardinal(hour) + (" hundred" if hour > 12 else " o'clock")
    return cardinal(hour) + (" oh " + ONES[minute] if minute < 10 else " " + cardinal(minute))


def date(day, month, yearly=None):
    """The day in words; None when there is no such day"""
    if not (1 <= day <= 31 and 1 <= month <= 12):
        return None
    if yearly is not None and yearly < 100:
        yearly += 2000
    return "the " + ordinal(day) + " of " + MONTHS[month - 1] + ("" if yearly is None else " " + year(yearly))
