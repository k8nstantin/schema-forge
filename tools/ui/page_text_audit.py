#!/usr/bin/env python3
"""Lists every place a design page says one of the given phrases (case-insensitive), with its line and the text around
it, so a review can check each claim, count or forbidden wording against its source. Exit 1 if any phrase marked
with a leading ! (forbidden) is found.

  python3 tools/ui/page_text_audit.py PAGE.html PHRASE [PHRASE ...]

  e.g. page_text_audit.py page.html '!cannot say yet' TIMESTAMP 'DATETIME'
"""
import re
import sys


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    lines = open(argv[0], encoding="utf-8").read().split("\n")
    bad = 0
    for raw in argv[1:]:
        forbidden = raw.startswith("!")
        phrase = raw[1:] if forbidden else raw
        rx = re.compile(re.escape(phrase), re.I)
        hits = [(no, m.start()) for no, line in enumerate(lines, 1) for m in rx.finditer(line)]
        print(f"== {'FORBIDDEN ' if forbidden else ''}{phrase!r}: {len(hits)}")
        for no, at in hits:
            line = lines[no - 1]
            print(f"   {no}: …{line[max(0, at - 70):at + len(phrase) + 70]}…")
        if forbidden and hits:
            bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
