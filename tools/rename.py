#!/usr/bin/env python3
"""Renames files and every reference to them, so a rename changes names and nothing else. Each OLD=NEW pair (paths from
the repository root) is moved with git mv, then every tracked text file is rewritten:
  - a Rust module (a .rs file under a crate's src/): in that crate's .rs files, `mod old;`, every path segment
    `old::` that is not part of a longer name, and `crate::old`, `super::old` and `self::old`; and anywhere, the
    file's name `old.rs`;
  - any other file: its name, wherever it stands as a name of its own (8.0.sql is not rewritten inside found-8.0.sql),
    and only when the path written before it, if any, ends the file's own folder.
With --dry-run it prints what it would change and changes nothing. It prints each file it rewrites and how many
references, and refuses a pair whose new path exists or whose old one is not tracked.

  python3 tools/rename.py [--dry-run] OLD=NEW [OLD=NEW ...]
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def git(*args):
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(f"git {' '.join(args)}: {r.stderr.strip()[:300]}")
    return r.stdout


def name_rule(old, new):
    """A file name standing as a name of its own (not preceded by a name character, '-' or '.', not followed by one),
    rewritten only when the path written before it, if any, ends the old file's own folder: src/types.rs names the
    renamed file, engines/mysql/src/live/catalog.rs another one."""
    folder = os.path.dirname(old) + "/"
    pattern = re.compile(r"(?<![\w./-])((?:[\w.-]+/)*)" + re.escape(os.path.basename(old)) + r"(?![\w])")

    def replace(m):
        prefix = m.group(1)
        return prefix + os.path.basename(new) if folder.endswith(prefix) else m.group(0)

    return pattern, replace


def rules(old, new):
    """The rewrites one pair makes: (file filter, pattern, replacement)."""
    out = [(lambda _p: True, *name_rule(old, new))]
    parts = old.split("/")
    if old.endswith(".rs") and "src" in parts:
        crate = "/".join(parts[: parts.index("src") + 1]) + "/"
        a, b = os.path.basename(old)[:-3], os.path.basename(new)[:-3]
        in_crate = lambda p, c=crate: p.startswith(c) and p.endswith(".rs")
        out.append((in_crate, re.compile(r"\bmod\s+" + a + r"\s*;"), f"mod {b};"))
        out.append((in_crate, re.compile(r"\b" + a + r"::"), f"{b}::"))
        out.append((in_crate, re.compile(r"\b(crate|super|self)::" + a + r"\b"), r"\1::" + b))
    return out


def main(argv):
    dry = "--dry-run" in argv
    pairs = [a.split("=", 1) for a in argv if a != "--dry-run"]
    if not pairs or any(len(p) != 2 for p in pairs):
        raise SystemExit(__doc__)
    tracked = set(git("ls-files").splitlines())
    for old, new in pairs:
        if old not in tracked:
            raise SystemExit(f"refused  {old} is not tracked")
        if os.path.exists(os.path.join(ROOT, new)):
            raise SystemExit(f"refused  {new} exists")
    every = [r for old, new in pairs for r in rules(old, new)]
    moved = {old: new for old, new in pairs}
    total = 0
    for path in sorted(tracked):
        full = os.path.join(ROOT, path)
        if not os.path.isfile(full):
            continue
        try:
            with open(full, encoding="utf-8") as f:
                text = f.read()
        except UnicodeDecodeError:
            continue
        after, count = text, 0
        target = moved.get(path, path)
        for applies, pattern, replacement in every:
            if applies(path) or applies(target):
                after, n = pattern.subn(replacement, after)
                count += n
        if count:
            total += count
            print(f"{'would rewrite' if dry else 'rewrote'}  {path}: {count}")
            if not dry:
                with open(full, "w", encoding="utf-8") as f:
                    f.write(after)
    for old, new in pairs:
        print(f"{'would move' if dry else 'moved'}  {old} -> {new}")
        if not dry:
            os.makedirs(os.path.dirname(os.path.join(ROOT, new)), exist_ok=True)
            git("mv", old, new)
    print(f"{len(pairs)} files, {total} references")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
