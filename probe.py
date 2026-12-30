"""Opt-in live checks with temporary media and hand-checked expectations."""
import argparse
from pathlib import Path
import tempfile
import time

from extract import acquire

CASES = [
    ("https://www.youtube.com/watch?v=FLd00Bx4tOk", (8, 0, "190g Flour")),
    ("https://www.youtube.com/shorts/WfSLrxCd5sU", (13, 2, "80 g spelt flour")),
    ("https://www.instagram.com/reel/Dd9OAo7NzsD/", (9, 2, "20g honey")),
    ("https://www.instagram.com/reel/CplTi90qdBh/", None),
    ("https://www.instagram.com/reel/DHm7knuzl1D/", None),
]

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--deep", action="store_true")
    args = parser.parse_args()
    failures = []
    for url, expected in CASES:
        start = time.monotonic()
        with tempfile.TemporaryDirectory() as tmp:
            analyze = args.deep and expected is not None and "watch" not in url
            draft = acquire(url, Path(tmp), deep=analyze)
            items = draft["ingredients"].splitlines()
            steps = draft["steps"].splitlines()
            print(url, round(time.monotonic() - start, 1), "s", len(items), "ingredients",
                  len(steps), "steps", draft["servings"], "servings", bool(draft["cover"]), "cover",
                  len(draft["frames"]), "frames", len(draft["evidence"]), "source chars",
                  draft["warning"], flush=True)
            if expected:
                count, servings, quantity = expected
                if (len(items) != count or draft["servings"] != servings or quantity not in draft["ingredients"]
                        or not steps or not draft["cover"] or (analyze and not draft["frames"])):
                    failures.append(url)
                    print(ascii(items), ascii([step[:45] for step in steps]))
            elif draft["warning"]:
                print("Restricted link fallback", draft["source"] == url)
    if failures:
        raise SystemExit(f"Check imports for {failures}")
