import contextlib
import json
import shlex
import time

number = 0


@contextlib.contextmanager
def step(name: str):
    """A part of the test. Says when it begins and how it ends, in one line of JSON after `strix-step`, for whoever shows the
    run; the tests of StrixApp do it in the same words (tests/e2e/report.py there)"""
    global number
    number += 1
    start = time.time()

    def tell(state: str, **more: object) -> None:
        about = {"run": RUN, "step": name, "state": state, "number": number, "of": STEPS}
        print("strix-step " + json.dumps(about | more, ensure_ascii=False), flush=True)

    tell("begins")
    try:
        with subtest(name):
            yield
    except BaseException as e:
        why = (str(e) or type(e).__name__)[:300]
        tell("failed", seconds=round(time.time() - start, 1), why=why)
        raise
    tell("ok", seconds=round(time.time() - start, 1))
