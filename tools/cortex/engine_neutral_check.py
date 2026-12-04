#!/usr/bin/env python3
"""Checks the shared schema is every engine's alike (rule cortex-and-engines; the owner, 2026-12-03: when the next
engine plugs in, engine_postgresql, nothing shared is redesigned): in the shared namespaces (cortex, knowledge,
insight, ui) of the installed schema (schema/dump/schema_forge.sql), no table or column name, no value a CHECK allows,
no function name holds a word an engine declares its own (engines/<engine>/engine_words.toml). Comments may name an
engine's words: they say what each engine calls a thing. Exit 1 on any hit, each named.

  python3 tools/cortex/engine_neutral_check.py
"""
import glob
import os
import re
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SHARED = ("cortex", "knowledge", "insight", "ui")


def main():
    words = {}
    for f in sorted(glob.glob(os.path.join(ROOT, "engines", "*", "engine_words.toml"))):
        for w in tomllib.load(open(f, "rb"))["words"]:
            words[w.lower()] = os.path.basename(os.path.dirname(f))
    text = open(os.path.join(ROOT, "schema", "dump", "schema_forge.sql"), encoding="utf-8").read()
    # the schema without its comments: COMMENT ON statements and -- lines
    body = re.sub(r"^COMMENT ON .*?';$", "", text, flags=re.M | re.S)
    body = re.sub(r"--[^\n]*", "", body)
    hits = []
    # a table ends at its closing parenthesis, a partitioned one's followed by its PARTITION BY
    for m in re.finditer(r"^CREATE TABLE ((\w+)\.(\w+)) \(\n(.*?)\n\)(?:\s+PARTITION BY [^;\n]+)?;", body, re.M | re.S):
        if m.group(2) not in SHARED:
            continue
        name, inner = m.group(1), m.group(4)
        names = [m.group(3)] + [c.group(1) for c in re.finditer(r'^\s+"?(\w+)"? ', inner, re.M) if c.group(1) != "CONSTRAINT"]
        literals = re.findall(r"'([^']*)'", inner)
        for w, engine in words.items():
            for n in names:
                if w in n.lower():
                    hits.append(f"{name}: names {n!r}, holding {engine}'s word {w!r}")
            for lit in literals:
                if re.search(rf"\b{re.escape(w)}\b", lit.lower()):
                    hits.append(f"{name}: allows the value {lit!r}, holding {engine}'s word {w!r}")
    for m in re.finditer(r"^CREATE FUNCTION ((\w+)\.(\w+))\(", body, re.M):
        if m.group(2) in SHARED:
            hits += [f"function {m.group(1)}: holds {e}'s word {w!r}" for w, e in words.items() if w in m.group(3).lower()]
    for h in sorted(set(hits)):
        print(f"FAIL  {h}")
    print(f"{'pass' if not hits else 'FAIL'}  engine neutral: {len(set(hits))} words of an engine in the shared schema "
          f"({len(words)} words of {len(set(words.values()))} engine(s) checked across {', '.join(SHARED)})")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
