#!/usr/bin/env python3
"""No engine named in axon's or the UI's code (specs/tasks/SF-208-ui-phases.xml, rule no-engine-name): every word an
engine declares its own (engines/<engine>/engine_words.toml, the words tools/cortex/engine_neutral_check.py holds the
shared schema to) is looked for, as a whole word and in any case, in every source file of crates/axon/src and ui/src.
A comment may name an engine's word to say what an engine calls a thing; code and strings may not: engines, versions,
flavours and kinds come from the store. Each hit is printed with its file and line; exit 1 on any.

  python3 tools/ui/ui_engine_neutral_check.py
"""
import glob
import os
import re
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCES = [("crates/axon/src", (".rs",)), ("ui/src", (".ts", ".tsx", ".css"))]


def code_of(line, ext):
    """The line without its comment: // for Rust and TypeScript, /* */ kept simple for CSS."""
    if ext == ".css":
        return re.sub(r"/\*.*?\*/", "", line)
    return re.sub(r"//.*$", "", line)


def main():
    words = {}
    for f in sorted(glob.glob(os.path.join(ROOT, "engines", "*", "engine_words.toml"))):
        for w in tomllib.load(open(f, "rb"))["words"]:
            words[w.lower()] = os.path.basename(os.path.dirname(f))
    pattern = re.compile(r"\b(" + "|".join(re.escape(w) for w in sorted(words, key=len, reverse=True)) + r")\b", re.I)
    hits, files = [], 0
    for folder, exts in SOURCES:
        for path in sorted(glob.glob(os.path.join(ROOT, folder, "**", "*"), recursive=True)):
            if not path.endswith(exts):
                continue
            files += 1
            ext = os.path.splitext(path)[1]
            in_block = False
            for i, line in enumerate(open(path, encoding="utf-8"), 1):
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
                for m in pattern.finditer(code_of(text, ext)):
                    hits.append(f"{os.path.relpath(path, ROOT)}:{i}: {m.group(0)} ({words[m.group(0).lower()]}'s word)")
    for h in hits:
        print(f"  FAIL  {h}")
    print(f"{'pass' if not hits else 'FAIL'}  no engine named in axon or the UI: {files} files read, {len(hits)} engine words in code, "
          f"{len(words)} words of {len(set(words.values()))} engines looked for")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
