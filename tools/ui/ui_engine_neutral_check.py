#!/usr/bin/env python3
"""No engine named in axon's or the UI's code (specs/tasks/SF-208-ui-phases.xml, rule no-engine-name): every word an
engine declares its own (engines/<engine>/engine_words.toml, the words tools/cortex/engine_neutral_check.py holds the
shared schema to) is looked for, as a whole word and in any case, in every source file of crates/axon/src, crates/engine_live/src (the
contract every engine keeps) and ui/src; crates/engines_installed is the one place that names the installed engines.
A comment may name an engine's word to say what an engine calls a thing; code and strings may not: engines, versions,
flavours and kinds come from the store. Each hit is printed with its file and line; exit 1 on any.

  python3 tools/ui/ui_engine_neutral_check.py            (the code)
  python3 tools/ui/ui_engine_neutral_check.py --prove    (planted lines: the check finds what it must and nothing else)
"""
import glob
import os
import re
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCES = [("crates/axon/src", (".rs",)), ("crates/engine_live/src", (".rs",)), ("ui/src", (".ts", ".tsx", ".css"))]


def code_of(line, ext):
    """The line without its comment: // for Rust and TypeScript, /* */ kept simple for CSS."""
    if ext == ".css":
        return re.sub(r"/\*.*?\*/", "", line)
    # a // inside a string ("http://...") is the string's, not a comment: cut only at a // outside quotes
    quote, i = None, 0
    while i < len(line):
        c = line[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = None
        elif c in "\"'`":
            quote = c
        elif line.startswith("//", i):
            return line[:i]
        i += 1
    return line


def hits_in(lines, ext, pattern):
    """(line number, word) for every engine word in the code of these lines, comments left out."""
    found, in_block = [], False
    for i, line in enumerate(lines, 1):
        text = line
        if ext == ".css":
            if in_block:
                if "*/" not in text:
                    continue
                text, in_block = text.split("*/", 1)[1], False
            if "/*" in text and "*/" not in text.split("/*", 1)[1]:
                text, in_block = text.split("/*", 1)[0], True
        if text.lstrip().startswith(("//", "//!", "///")):
            continue
        found += [(i, m.group(0)) for m in pattern.finditer(code_of(text, ext))]
    return found


def prove(words, pattern):
    """Planted lines, each with the hits it must give: the check is shown to find a word in code and in a string,
    after a URL in a string too, and to leave a comment alone."""
    w = sorted(words)[0]
    planted = [
        (".tsx", [f"const e = \"{w}\";"], 1),
        (".tsx", [f"const u = \"http://127.0.0.1/{w}\";"], 1),
        (".tsx", [f"// {w} calls this a table"], 0),
        (".tsx", [f"const n = 1; // {w} calls this a table"], 0),
        (".rs", [f"let e = \"{w}\";"], 1),
        (".css", ["/* a comment", f"  {w} */ .k0 {{ color: red }}"], 0),
        (".css", [f".{w}-tag {{ color: red }}"], 1),
    ]
    bad = 0
    for ext, lines, want in planted:
        got = len(hits_in(lines, ext, pattern))
        ok = got == want
        bad += not ok
        print(f"  {'pass' if ok else 'FAIL'}  planted {ext} {lines!r}: {got} hits, {want} wanted")
    print(f"{'pass' if not bad else 'FAIL'}  the check finds what is planted: {len(planted) - bad} of {len(planted)}")
    return 1 if bad else 0


def main():
    words = {}
    for f in sorted(glob.glob(os.path.join(ROOT, "engines", "*", "engine_words.toml"))):
        for w in tomllib.load(open(f, "rb"))["words"]:
            words[w.lower()] = os.path.basename(os.path.dirname(f))
    pattern = re.compile(r"\b(" + "|".join(re.escape(w) for w in sorted(words, key=len, reverse=True)) + r")\b", re.I)
    if "--prove" in sys.argv[1:]:
        return prove(words, pattern)
    hits, files = [], 0
    for folder, exts in SOURCES:
        for path in sorted(glob.glob(os.path.join(ROOT, folder, "**", "*"), recursive=True)):
            if not path.endswith(exts):
                continue
            files += 1
            ext = os.path.splitext(path)[1]
            for i, word in hits_in(open(path, encoding="utf-8"), ext, pattern):
                hits.append(f"{os.path.relpath(path, ROOT)}:{i}: {word} ({words[word.lower()]}'s word)")
    for h in hits:
        print(f"  FAIL  {h}")
    print(f"{'pass' if not hits else 'FAIL'}  no engine named in axon or the UI: {files} files read, {len(hits)} engine words in code, "
          f"{len(words)} words of {len(set(words.values()))} engines looked for")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
